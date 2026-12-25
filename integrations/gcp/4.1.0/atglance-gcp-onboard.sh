#!/usr/bin/env bash
# AtGlance Google Cloud Connect: onboarding (premium feature cloud_connect_gcp, console 4.0.0+).
#
# Gives the AtGlance Management Console read-only access to a Google Cloud organization, a folder
# or one project. Run it in Cloud Shell, or anywhere with gcloud signed in as a user who can set
# IAM policy on that scope and create service accounts in the host project.
#
#   bash atglance-gcp-onboard.sh --jwks B64 --issuer URL
#                                     workload identity (recommended): the console signs in with
#                                     its own key; no secret leaves this project
#   bash atglance-gcp-onboard.sh --metadata-sa EMAIL
#                                     the console runs on Google Cloud as EMAIL
#   bash atglance-gcp-onboard.sh --sa-key
#                                     a service account key file (not recommended)
#   bash atglance-gcp-onboard.sh --revoke
#                                     removes what this script created
#
# Options:
#   --organization ID         scope: the organization (default: the host project's organization)
#   --folder ID               scope: one folder and everything under it
#   --project ID              scope: one project (also used when there is no organization)
#   --host-project P          where the service account and the identity pool live
#                             (default: the current gcloud project)
#   --jwks B64                the console's public key set, from the wizard (base64)
#   --issuer URL              the console's issuer, from the wizard
#   --metadata-sa EMAIL       let this attached service account impersonate the reader
#   --sa-key                  create a JSON key for the reader (not recommended)
#   --billing-project P       project of the Cloud Billing export in BigQuery (optional)
#   --billing-dataset D       dataset of the Cloud Billing export (optional)
#   --security-scanning       also grant roles/iam.securityReviewer and roles/viewer on the scope
#                             (read-only), for the console's security scanner (opt-in)
#   --revoke                  remove the bindings, the identity pool and the service account
#
# Only read access is granted: roles/cloudasset.viewer and roles/browser on the scope, and, for
# costs, BigQuery read access to the billing export dataset only; with --security-scanning also
# roles/iam.securityReviewer and roles/viewer on the scope. Running it again is safe.
#
# Exit codes: 0 done, 1 usage or gcloud error, 2 not signed in, 3 missing permission.
set -euo pipefail

VERSION="4.1.0"
SA_NAME="atglance-reader"
POOL="atglance"
PROVIDER="atglance-console"
SUBJECT="atglance-console"
ORG=""; FOLDER=""; PROJECT=""; HOST=""
JWKS=""; ISSUER=""; METADATA_SA=""; SA_KEY=0
BILLING_PROJECT=""; BILLING_DATASET=""; REVOKE=0
ROLES="roles/cloudasset.viewer roles/browser"
SCAN_ROLES="roles/iam.securityReviewer roles/viewer"
SECURITY_SCANNING=0

say()  { printf '  %s\n' "$*"; }
ok()   { printf '  \033[32mok\033[0m  %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m   %s\n' "$*" >&2; }
die()  { printf '  \033[31mx\033[0m   %s\n' "$1" >&2; exit "${2:-1}"; }
usage() { sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --organization) ORG="${2:-}"; shift 2 ;;
        --folder) FOLDER="${2:-}"; shift 2 ;;
        --project) PROJECT="${2:-}"; shift 2 ;;
        --host-project) HOST="${2:-}"; shift 2 ;;
        --jwks) JWKS="${2:-}"; shift 2 ;;
        --issuer) ISSUER="${2:-}"; shift 2 ;;
        --metadata-sa) METADATA_SA="${2:-}"; shift 2 ;;
        --sa-key) SA_KEY=1; shift ;;
        --billing-project) BILLING_PROJECT="${2:-}"; shift 2 ;;
        --billing-dataset) BILLING_DATASET="${2:-}"; shift 2 ;;
        --security-scanning) SECURITY_SCANNING=1; shift ;;
        --revoke) REVOKE=1; shift ;;
        -h|--help) usage 0 ;;
        *) warn "Unknown option: $1"; usage 1 ;;
    esac
done

command -v gcloud >/dev/null || die "gcloud is not installed. Use Cloud Shell."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- Pre-flight: nothing below changes anything until every check has passed. ---------------
echo "AtGlance Google Cloud Connect onboarding $VERSION"
USER_ACCOUNT="$(gcloud config get-value account 2>/dev/null || true)"
[ -n "$USER_ACCOUNT" ] || die "Not signed in to Google Cloud. Run 'gcloud auth login' or use Cloud Shell." 2
TOKEN="$(gcloud auth print-access-token 2>/dev/null)" || die "Not signed in to Google Cloud. Run 'gcloud auth login'." 2
ok "Signed in as $USER_ACCOUNT"
[ -n "$HOST" ] || HOST="$(gcloud config get-value project 2>/dev/null || true)"
[ -n "$HOST" ] || die "No host project. Pass --host-project, or run 'gcloud config set project PROJECT'."
HOST_NUMBER="$(gcloud projects describe "$HOST" --format='value(projectNumber)' 2>/dev/null)" || die "Cannot read project $HOST: check the ID and your access." 3
SA_EMAIL="$SA_NAME@$HOST.iam.gserviceaccount.com"
ok "Host project $HOST ($HOST_NUMBER)"

modes=0
[ -n "$JWKS" ] && modes=$((modes + 1)); [ -n "$METADATA_SA" ] && modes=$((modes + 1)); [ "$SA_KEY" -eq 1 ] && modes=$((modes + 1))
if [ "$REVOKE" -eq 0 ]; then
    [ "$modes" -eq 1 ] || die "Choose one sign-in: --jwks with --issuer (recommended), --metadata-sa or --sa-key."
    if [ -n "$JWKS" ]; then
        [[ "$ISSUER" =~ ^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*)?$ ]] || die "--issuer is required with --jwks: copy it from the console wizard."
        printf '%s' "$JWKS" | base64 -d > "$WORK/jwks.json" 2>/dev/null && grep -q '"keys"' "$WORK/jwks.json" \
            || die "--jwks is not a key set: copy the command from the console wizard again."
    fi
    if [ -n "$METADATA_SA" ]; then
        [[ "$METADATA_SA" =~ ^[a-z0-9-]+@[a-z0-9.-]+\.gserviceaccount\.com$ ]] || die "--metadata-sa is a service account email (name@project.iam.gserviceaccount.com)."
    fi
fi

# Scope: organization, folder or project. Without one, the host project's organization, else the project.
if [ -z "$ORG$FOLDER$PROJECT" ]; then
    ORG="$(gcloud projects get-ancestors "$HOST" --format='value(id,type)' 2>/dev/null | awk '$2=="organization"{print $1}')"
    if [ -z "$ORG" ]; then
        PROJECT="$HOST"
        warn "Project $HOST is not in an organization: connecting this project only (project mode)."
    fi
fi
if [ -n "$ORG" ]; then SCOPE="organizations/$ORG"; MODE="organization"
elif [ -n "$FOLDER" ]; then SCOPE="folders/$FOLDER"; MODE="folder"
else SCOPE="projects/$PROJECT"; MODE="project"; fi
ok "Scope $SCOPE"

test_perms() { # $1 resource (organizations/1, projects/p), $2.. permissions; prints the missing ones
    local resource="$1"; shift
    local body; body="{\"permissions\":[$(printf '"%s",' "$@" | sed 's/,$//')]}"
    local granted
    granted="$(curl -fsS -X POST -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
        "https://cloudresourcemanager.googleapis.com/v3/$resource:testIamPermissions" -d "$body" 2>/dev/null || echo '{}')"
    for p in "$@"; do printf '%s' "$granted" | grep -q "\"$p\"" || printf '%s ' "$p"; done
}
if [ "$REVOKE" -eq 0 ]; then
    case "$MODE" in
        organization) MISSING="$(test_perms "$SCOPE" resourcemanager.organizations.setIamPolicy)" ;;
        folder) MISSING="$(test_perms "$SCOPE" resourcemanager.folders.setIamPolicy)" ;;
        *) MISSING="$(test_perms "$SCOPE" resourcemanager.projects.setIamPolicy)" ;;
    esac
    MISSING="$MISSING$(test_perms "projects/$HOST" iam.serviceAccounts.create serviceusage.services.enable resourcemanager.projects.get)"
    [ -n "$JWKS" ] && MISSING="$MISSING$(test_perms "projects/$HOST" iam.workloadIdentityPools.create iam.workloadIdentityPoolProviders.create)"
    [ -z "$MISSING" ] || die "You are missing: ${MISSING% }. Ask for Organization Administrator (or Security Admin) on $SCOPE and Owner of $HOST." 3
    ok "You have the permissions this script needs"
    if [ "$SA_KEY" -eq 1 ]; then
        ENFORCED="$(gcloud resource-manager org-policies describe iam.disableServiceAccountKeyCreation --effective --project "$HOST" \
            --format='value(booleanPolicy.enforced)' 2>/dev/null || true)"
        [ "$ENFORCED" != "True" ] || die "Your organization forbids service account keys (iam.disableServiceAccountKeyCreation). That is good practice: use workload identity (--jwks) instead." 3
    fi
fi

bind_scope() { # $1 add|remove, $2 member, $3 role
    case "$MODE" in
        organization) gcloud organizations "$1-iam-policy-binding" "$ORG" --member "$2" --role "$3" --condition=None --quiet >/dev/null ;;
        folder) gcloud resource-manager folders "$1-iam-policy-binding" "$FOLDER" --member "$2" --role "$3" --condition=None --quiet >/dev/null ;;
        *) gcloud projects "$1-iam-policy-binding" "$PROJECT" --member "$2" --role "$3" --condition=None --quiet >/dev/null ;;
    esac
}
PRINCIPAL="principal://iam.googleapis.com/projects/$HOST_NUMBER/locations/global/workloadIdentityPools/$POOL/subject/$SUBJECT"
AUDIENCE="//iam.googleapis.com/projects/$HOST_NUMBER/locations/global/workloadIdentityPools/$POOL/providers/$PROVIDER"

# --- Revoke --------------------------------------------------------------------------------
if [ "$REVOKE" -eq 1 ]; then
    for role in $ROLES $SCAN_ROLES; do bind_scope remove "serviceAccount:$SA_EMAIL" "$role" 2>/dev/null && ok "Removed $role on $SCOPE" || true; done
    gcloud iam workload-identity-pools delete "$POOL" --location=global --project "$HOST" --quiet >/dev/null 2>&1 && ok "Deleted the identity pool $POOL" || true
    gcloud iam service-accounts delete "$SA_EMAIL" --project "$HOST" --quiet >/dev/null 2>&1 && ok "Deleted $SA_EMAIL" || true
    say "Done. Bindings on the billing dataset, if any, are removed with the service account."
    exit 0
fi

# --- Apply ----------------------------------------------------------------------------------
SERVICES="cloudasset.googleapis.com cloudresourcemanager.googleapis.com iam.googleapis.com iamcredentials.googleapis.com sts.googleapis.com cloudbilling.googleapis.com"
[ -n "$BILLING_PROJECT" ] && SERVICES="$SERVICES bigquery.googleapis.com"
# shellcheck disable=SC2086
gcloud services enable $SERVICES --project "$HOST" >/dev/null || die "Cannot enable the APIs in $HOST."
ok "APIs enabled in $HOST"

if ! gcloud iam service-accounts describe "$SA_EMAIL" --project "$HOST" >/dev/null 2>&1; then
    gcloud iam service-accounts create "$SA_NAME" --project "$HOST" --display-name "AtGlance Cloud Connect (read-only)" >/dev/null
    sleep 5 # a new service account takes a moment to show in IAM
fi
ok "Service account $SA_EMAIL"
[ "$SECURITY_SCANNING" -eq 1 ] && ROLES="$ROLES $SCAN_ROLES"
for role in $ROLES; do
    bind_scope add "serviceAccount:$SA_EMAIL" "$role" || die "Cannot grant $role on $SCOPE." 3
    ok "Granted $role on $SCOPE"
done

KEY_FILE=""
if [ -n "$JWKS" ]; then
    if ! gcloud iam workload-identity-pools describe "$POOL" --location=global --project "$HOST" >/dev/null 2>&1; then
        gcloud iam workload-identity-pools create "$POOL" --location=global --project "$HOST" --display-name "AtGlance" >/dev/null
    fi
    if gcloud iam workload-identity-pools providers describe "$PROVIDER" --location=global --workload-identity-pool "$POOL" --project "$HOST" >/dev/null 2>&1; then
        gcloud iam workload-identity-pools providers update-oidc "$PROVIDER" --location=global --workload-identity-pool "$POOL" --project "$HOST" \
            --issuer-uri "$ISSUER" --jwk-json-path "$WORK/jwks.json" --attribute-mapping "google.subject=assertion.sub" \
            --attribute-condition "assertion.sub=='$SUBJECT'" >/dev/null
    else
        gcloud iam workload-identity-pools providers create-oidc "$PROVIDER" --location=global --workload-identity-pool "$POOL" --project "$HOST" \
            --issuer-uri "$ISSUER" --jwk-json-path "$WORK/jwks.json" --attribute-mapping "google.subject=assertion.sub" \
            --attribute-condition "assertion.sub=='$SUBJECT'" >/dev/null
    fi
    gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" --project "$HOST" --role roles/iam.workloadIdentityUser --member "$PRINCIPAL" >/dev/null
    ok "Workload identity: the console's key may act as $SA_EMAIL"
elif [ -n "$METADATA_SA" ]; then
    gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" --project "$HOST" --role roles/iam.serviceAccountTokenCreator --member "serviceAccount:$METADATA_SA" >/dev/null
    ok "$METADATA_SA may act as $SA_EMAIL"
else
    KEY_FILE="$PWD/atglance-reader-key.json"
    gcloud iam service-accounts keys create "$KEY_FILE" --iam-account "$SA_EMAIL" --project "$HOST" >/dev/null
    chmod 600 "$KEY_FILE"
    warn "Key file $KEY_FILE: upload it in the console, then delete it here. It does not expire."
fi

BILLING_TABLE=""
if [ -n "$BILLING_PROJECT" ] && [ -n "$BILLING_DATASET" ]; then
    gcloud projects add-iam-policy-binding "$BILLING_PROJECT" --member "serviceAccount:$SA_EMAIL" --role roles/bigquery.jobUser --condition=None --quiet >/dev/null \
        || die "Cannot grant roles/bigquery.jobUser on $BILLING_PROJECT." 3
    bq add-iam-policy-binding --member="serviceAccount:$SA_EMAIL" --role=roles/bigquery.dataViewer "$BILLING_PROJECT:$BILLING_DATASET" >/dev/null 2>&1 \
        || die "Cannot grant roles/bigquery.dataViewer on the dataset $BILLING_PROJECT:$BILLING_DATASET." 3
    TABLES="$(bq ls --max_results 1000 --format=csv "$BILLING_PROJECT:$BILLING_DATASET" 2>/dev/null | cut -d, -f1 || true)"
    BILLING_TABLE="$(printf '%s\n' "$TABLES" | grep -m1 '^gcp_billing_export_resource_v1_' || printf '%s\n' "$TABLES" | grep -m1 '^gcp_billing_export_v1_' || true)"
    if [ -n "$BILLING_TABLE" ]; then
        BILLING_TABLE="$BILLING_PROJECT.$BILLING_DATASET.$BILLING_TABLE"
        ok "Billing export $BILLING_TABLE"
    else
        warn "No billing export table in $BILLING_PROJECT:$BILLING_DATASET yet. Turn it on in Billing > Billing export > BigQuery export (Detailed usage cost)."
    fi
fi

echo
echo "Done. Enter these values in the console (Cloud Connections > Add a connection > Google Cloud):"
echo "MODE=$MODE"
echo "SCOPE=$SCOPE"
echo "HOST_PROJECT=$HOST"
echo "SA_EMAIL=$SA_EMAIL"
[ -n "$JWKS" ] && echo "WIF_AUDIENCE=$AUDIENCE"
[ -n "$KEY_FILE" ] && echo "KEY_FILE=$KEY_FILE"
[ -n "$BILLING_TABLE" ] && echo "BILLING_TABLE=$BILLING_TABLE"
exit 0
