#!/usr/bin/env bash
# AtGlance Azure Cloud Connect: onboarding (premium feature cloud_connect_azure, console 4.0.0+).
#
# Gives the AtGlance Management Console read-only access to an Azure tenant. Run it in Azure
# Cloud Shell (Bash) or anywhere with Azure CLI 2.60+ signed in (az login) to the tenant.
#
#   bash atglance-azure-onboard.sh                       service principal + certificate,
#                                                        roles at the Tenant Root Management Group
#   bash atglance-azure-onboard.sh --per-subscription    roles on each enabled subscription instead
#   bash atglance-azure-onboard.sh --managed-identity <principal-id>
#                                                        roles only, for the console's managed identity
#   bash atglance-azure-onboard.sh --rotate-cert         adds a new certificate to the existing app
#   bash atglance-azure-onboard.sh --revoke [--delete-app]
#                                                        removes the role assignments (and the app)
#
# Options:
#   --tenant ID             tenant to onboard (default: the signed-in tenant)
#   --name NAME             app registration name (default: atglance-cloud-connect)
#   --cert-years N          certificate validity in years, 1 to 2 (default: 1)
#   --per-subscription      assign the roles on every enabled subscription of the tenant, not at
#                           the Tenant Root Management Group (new subscriptions then need a re-run)
#   --subscriptions IDS     with --per-subscription: only these subscriptions (comma separated)
#   --managed-identity ID   object (principal) ID of the console's managed identity; no app or
#                           certificate is created
#   --rotate-cert           add a new certificate to the existing app; the old one keeps working
#                           until you remove it (docs/integrations/azure-connect.md)
#   --revoke                remove the AtGlance role assignments made by this script
#   --delete-app            with --revoke: also delete the app registration and its certificates
#   --security-scanning     also assign Security Reader (read-only), for the console's security
#                           scanner (opt-in; --revoke always removes it)
#
# Only built-in read-only roles are assigned: Reader and Cost Management Reader, and Security
# Reader with --security-scanning. Nothing in this script grants write access. Running it again changes nothing that is already in place.
#
# Exit codes: 0 done, 1 usage or Azure CLI error, 2 not signed in, 3 missing permission to assign
# roles at the chosen scope.
set -euo pipefail

NAME="atglance-cloud-connect"
TENANT=""
CERT_YEARS=1
PER_SUBSCRIPTION=0
SUBSCRIPTIONS=""
MI_PRINCIPAL=""
ROTATE=0
REVOKE=0
DELETE_APP=0

# Built-in role definition IDs (the same in every tenant).
READER_ROLE="acdd72a7-3385-48ef-bd42-f606fba81ae7"
COST_READER_ROLE="72fafb9e-0641-4937-9268-a91bfd8191a3"
SECURITY_READER_ROLE="39bc4728-0917-49c7-9d2c-d95423bc2eb4"
SECURITY_SCANNING=0
ROLE_NAMES=("Reader" "Cost Management Reader")
ROLE_IDS=("$READER_ROLE" "$COST_READER_ROLE")

say()  { printf '  %s\n' "$*"; }
ok()   { printf '  \033[32mok\033[0m  %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m   %s\n' "$*" >&2; }
die()  {
    printf '  \033[31mx\033[0m   %s\n' "$1" >&2
    # Stopped after a new certificate was made: say where it is, or it is lost (a second run
    # reuses the app and makes no new one).
    if [ -n "${CERT_FILE:-}" ]; then
        printf '  \033[33m!\033[0m   %s\n' "The new certificate (with its private key) is $CERT_FILE. Keep it for the console: a second run does not print it again." >&2
    fi
    exit "${2:-1}"
}

usage() { sed -n '2,34p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --tenant) TENANT="${2:-}"; shift 2 ;;
        --name) NAME="${2:-}"; shift 2 ;;
        --cert-years) CERT_YEARS="${2:-}"; shift 2 ;;
        --per-subscription) PER_SUBSCRIPTION=1; shift ;;
        --subscriptions) SUBSCRIPTIONS="${2:-}"; shift 2 ;;
        --managed-identity) MI_PRINCIPAL="${2:-}"; shift 2 ;;
        --rotate-cert) ROTATE=1; shift ;;
        --revoke) REVOKE=1; shift ;;
        --delete-app) DELETE_APP=1; shift ;;
        --security-scanning) SECURITY_SCANNING=1; shift ;;
        -h|--help) usage 0 ;;
        *) warn "Unknown option: $1"; usage 1 ;;
    esac
done

GUID_RE='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
[[ "$CERT_YEARS" =~ ^[12]$ ]] || die "--cert-years must be 1 or 2."
[ -z "$MI_PRINCIPAL" ] || [[ "$MI_PRINCIPAL" =~ $GUID_RE ]] || die "--managed-identity needs the identity's object (principal) ID, a GUID."
[ -z "$SUBSCRIPTIONS" ] || [ "$PER_SUBSCRIPTION" = 1 ] || die "--subscriptions needs --per-subscription."
[ "$DELETE_APP" = 0 ] || [ "$REVOKE" = 1 ] || die "--delete-app needs --revoke."
# Security Reader: assigned when asked for, and always removed by --revoke.
if [ "$SECURITY_SCANNING" = 1 ] || [ "$REVOKE" = 1 ]; then
    ROLE_NAMES+=("Security Reader"); ROLE_IDS+=("$SECURITY_READER_ROLE")
fi
[ -z "$MI_PRINCIPAL" ] || [ "$ROTATE" = 0 ] || die "--rotate-cert is for the service principal, not a managed identity."
[ -n "$NAME" ] || die "--name must not be empty."

command -v az >/dev/null 2>&1 || die "Azure CLI (az) not found. Run this in Azure Cloud Shell or install the Azure CLI."
az account show >/dev/null 2>&1 || die "Not signed in. Run: az login${TENANT:+ --tenant $TENANT}" 2

SIGNED_IN_TENANT="$(az account show --query tenantId -o tsv)"
TENANT="${TENANT:-$SIGNED_IN_TENANT}"
[[ "$TENANT" =~ $GUID_RE ]] || die "--tenant must be the tenant ID (a GUID)."
[ "$TENANT" = "$SIGNED_IN_TENANT" ] || die "You are signed in to tenant $SIGNED_IN_TENANT, not $TENANT. Run: az login --tenant $TENANT" 2

ROOT_SCOPE="/providers/Microsoft.Management/managementGroups/$TENANT"

# The scopes that get the roles: the Tenant Root Management Group, or each subscription.
scopes() {
    if [ "$PER_SUBSCRIPTION" = 0 ]; then
        echo "$ROOT_SCOPE"
        return
    fi
    if [ -n "$SUBSCRIPTIONS" ]; then
        tr ',' '\n' <<<"$SUBSCRIPTIONS" | sed 's/[[:space:]]//g' | sed '/^$/d' | sed 's#^#/subscriptions/#'
        return
    fi
    az account list --all --query "[?tenantId=='$TENANT' && state=='Enabled'].id" -o tsv | sed 's#^#/subscriptions/#'
}

# Prints the number of assignments of role $2 to principal $1 directly on scope $3.
assignment_count() {
    az role assignment list --assignee "$1" --role "$2" --scope "$3" --query "length([?scope=='$3'])" -o tsv 2>/dev/null || echo 0
}

ROOT_HELP="You cannot assign roles at the Tenant Root Management Group.
      You need Owner or User Access Administrator there. A Global Administrator can get it:
      Microsoft Entra ID > Properties > Access management for Azure resources > Yes, then sign in again.
      Or run with --per-subscription to assign the roles on each subscription instead."

# Whether the signed-in user may create role assignments at scope $1, checked before anything is
# created. 1: may not (no such permission, or no access at all). 0: may, or it could not be checked
# (the role assignment itself then decides).
can_assign() {
    local out
    command -v jq >/dev/null 2>&1 || return 0
    if ! out="$(az rest --method get --url "https://management.azure.com$1/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -o json 2>&1)"; then
        case "$out" in *AuthorizationFailed*|*Forbidden*|*"does not have authorization"*) return 1 ;; esac
        return 0
    fi
    jq -e '
        def grants: map(ascii_downcase) | any(. == "*" or . == "microsoft.authorization/*" or . == "microsoft.authorization/roleassignments/*" or . == "microsoft.authorization/roleassignments/write");
        def denies: map(ascii_downcase) | any(. == "microsoft.authorization/*" or . == "microsoft.authorization/*/write" or . == "microsoft.authorization/roleassignments/*" or . == "microsoft.authorization/roleassignments/write");
        [.value[] | select(((.actions // []) | grants) and (((.notActions // []) | denies) | not))] | length > 0
    ' >/dev/null <<<"$out"
}

assign() {
    local principal="$1" type="$2" scope="$3" i name id out tries
    for i in "${!ROLE_IDS[@]}"; do
        name="${ROLE_NAMES[$i]}"; id="${ROLE_IDS[$i]}"
        if [ "$(assignment_count "$principal" "$id" "$scope")" != "0" ]; then
            ok "$name on $scope (already assigned)"
            continue
        fi
        # A new service principal can take a minute to replicate; retry PrincipalNotFound.
        for tries in 1 2 3 4 5 6; do
            if out="$(az role assignment create --assignee-object-id "$principal" --assignee-principal-type "$type" \
                    --role "$id" --scope "$scope" -o none 2>&1)"; then
                ok "$name on $scope"
                break
            fi
            case "$out" in
                *PrincipalNotFound*|*"does not exist in the directory"*)
                    [ "$tries" -lt 6 ] || die "The principal $principal is still not visible to Azure RBAC. Wait a minute and run the script again."
                    sleep 10 ;;
                *AuthorizationFailed*|*"does not have authorization"*)
                    if [ "$scope" = "$ROOT_SCOPE" ]; then
                        die "$ROOT_HELP" 3
                    fi
                    die "You cannot assign roles on $scope (Owner or User Access Administrator needed there)." 3 ;;
                *)
                    die "Role assignment failed for $name on $scope: $(head -n 3 <<<"$out")" ;;
            esac
        done
    done
}

unassign() {
    local principal="$1" scope="$2" i ids
    for i in "${!ROLE_IDS[@]}"; do
        ids="$(az role assignment list --assignee "$principal" --role "${ROLE_IDS[$i]}" --scope "$scope" --query "[?scope=='$scope'].id" -o tsv 2>/dev/null || true)"
        if [ -z "$ids" ]; then
            say "${ROLE_NAMES[$i]} on $scope: not assigned"
            continue
        fi
        # shellcheck disable=SC2086
        az role assignment delete --ids $ids -o none
        ok "Removed ${ROLE_NAMES[$i]} on $scope"
    done
}

echo
echo "AtGlance Azure Cloud Connect onboarding"
say "Tenant: $TENANT"

# ---- Managed identity: role assignments only --------------------------------------------------
if [ -n "$MI_PRINCIPAL" ]; then
    say "Managed identity (object ID): $MI_PRINCIPAL"
    mapfile -t SCOPE_LIST < <(scopes)
    [ "${#SCOPE_LIST[@]}" -gt 0 ] || die "No enabled subscriptions found in tenant $TENANT."
    for s in "${SCOPE_LIST[@]}"; do
        if [ "$REVOKE" = 1 ]; then unassign "$MI_PRINCIPAL" "$s"; else assign "$MI_PRINCIPAL" ServicePrincipal "$s"; fi
    done
    echo
    if [ "$REVOKE" = 0 ]; then
        say "Done. In the console: Cloud Connections > Connect Azure,"
        say "choose Managed identity, tenant ID $TENANT, and the identity's client ID if it is user-assigned."
    fi
    exit 0
fi

# ---- Service principal with a certificate -----------------------------------------------------
APP_ID="$(az ad app list --display-name "$NAME" --query "[0].appId" -o tsv 2>/dev/null || true)"

if [ "$REVOKE" = 1 ]; then
    [ -n "$APP_ID" ] || die "No app registration named $NAME in this tenant; nothing to revoke." 1
    SP_ID="$(az ad sp show --id "$APP_ID" --query id -o tsv 2>/dev/null || true)"
    if [ -n "$SP_ID" ]; then
        mapfile -t SCOPE_LIST < <(scopes)
        for s in "${SCOPE_LIST[@]}"; do unassign "$SP_ID" "$s"; done
    fi
    if [ "$DELETE_APP" = 1 ]; then
        az ad app delete --id "$APP_ID"
        ok "Deleted app registration $NAME ($APP_ID) with its service principal and certificates"
    fi
    echo
    say "Access revoked. Disconnect the tenant in the console too (Cloud Connections)."
    exit 0
fi

# Check the role permission first: never leave an app registration and a certificate behind when
# the roles cannot be assigned.
if [ "$PER_SUBSCRIPTION" = 0 ] && ! can_assign "$ROOT_SCOPE"; then
    die "$ROOT_HELP" 3
fi

CERT_FILE=""
if [ -z "$APP_ID" ]; then
    # No role here: the roles are assigned below, at the scope chosen.
    out="$(az ad sp create-for-rbac --name "$NAME" --create-cert --years "$CERT_YEARS" -o json)"
    APP_ID="$(az ad app list --display-name "$NAME" --query "[0].appId" -o tsv)"
    CERT_FILE="$(sed -n 's/.*"fileWithCertAndPrivateKey": *"\([^"]*\)".*/\1/p' <<<"$out")"
    ok "Created app registration and service principal $NAME ($APP_ID) with a certificate"
else
    ok "App registration $NAME exists ($APP_ID)"
    az ad sp show --id "$APP_ID" >/dev/null 2>&1 || { az ad sp create --id "$APP_ID" -o none; ok "Created its service principal"; }
    CERTS="$(az ad app credential list --id "$APP_ID" --cert --query "length(@)" -o tsv)"
    SECRETS="$(az ad app credential list --id "$APP_ID" --query "length(@)" -o tsv)"
    [ "$SECRETS" = "0" ] || warn "The app has $SECRETS client secret(s). AtGlance does not use secrets; remove them: az ad app credential list --id $APP_ID"
    if [ "$ROTATE" = 1 ] || [ "$CERTS" = "0" ]; then
        out="$(az ad app credential reset --id "$APP_ID" --create-cert --append --years "$CERT_YEARS" -o json)"
        CERT_FILE="$(sed -n 's/.*"fileWithCertAndPrivateKey": *"\([^"]*\)".*/\1/p' <<<"$out")"
        ok "Added a new certificate (existing certificates still work until you remove them)"
    else
        ok "A certificate is already registered ($CERTS). No .pem file for the console? Run again with --rotate-cert."
    fi
fi

SP_ID="$(az ad sp show --id "$APP_ID" --query id -o tsv)"
[ -n "$SP_ID" ] || die "Could not read the service principal of $APP_ID."

mapfile -t SCOPE_LIST < <(scopes)
[ "${#SCOPE_LIST[@]}" -gt 0 ] || die "No enabled subscriptions found in tenant $TENANT."
for s in "${SCOPE_LIST[@]}"; do assign "$SP_ID" ServicePrincipal "$s"; done

if [ -n "$CERT_FILE" ]; then
    chmod 600 "$CERT_FILE" 2>/dev/null || true
    EXPIRES="$(openssl x509 -enddate -noout -in "$CERT_FILE" 2>/dev/null | cut -d= -f2 || true)"
fi

echo
echo "Enter these in the console: Cloud Connections > Connect Azure"
say "Tenant ID:   $TENANT"
say "Client ID:   $APP_ID"
if [ -n "$CERT_FILE" ]; then
    say "Certificate: $CERT_FILE${EXPIRES:+ (expires $EXPIRES)}"
    echo
    warn "The certificate file holds the private key. Upload it to the console, then delete it here:"
    warn "  rm -f '$CERT_FILE'"
    warn "In Cloud Shell: download it first (Manage files > Download), and keep no other copy."
else
    say "Certificate: unchanged (the console keeps using the one it has)"
fi
[ "$PER_SUBSCRIPTION" = 0 ] || warn "Per-subscription roles: subscriptions created later need this script run again."
