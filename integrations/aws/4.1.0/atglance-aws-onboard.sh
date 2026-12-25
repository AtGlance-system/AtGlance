#!/usr/bin/env bash
# AtGlance AWS Cloud Connect: onboarding (premium feature cloud_connect_aws, console 4.0.0+).
#
# Gives the AtGlance Management Console read-only access to an AWS Organization or one account.
# Run it in AWS CloudShell, or anywhere with AWS CLI v2 signed in to the management account (or a
# CloudFormation StackSets delegated administrator account), or to the one account.
#
#   bash atglance-aws-onboard.sh --external-id ID --console-principal ARN
#                                     organization: AtGlanceHub here, AtGlanceReader in every account
#   bash atglance-aws-onboard.sh --external-id ID --console-principal ARN --per-account
#                                     this account only: AtGlanceReader trusts the console directly
#   bash atglance-aws-onboard.sh --revoke [--per-account]
#                                     deletes the AtGlance stacks and StackSets (the cost bucket stays)
#
# Options:
#   --external-id ID          the External ID shown in the console wizard (16 to 128 characters)
#   --console-principal ARN   the console's AWS identity: its instance or task role, its Roles
#                             Anywhere role, or an IAM user
#   --per-account             single-account mode (no Organization needed)
#   --regions LIST            regions to index, comma separated (default: every enabled region)
#   --aggregator-region R     Resource Explorer aggregator region (default: this CloudShell region)
#   --no-cur                  do not create the cost export (costs then come from Cost Explorer or
#                             list prices)
#   --cur-bucket NAME         bucket for the cost export (default: atglance-cur-<account>-<random>)
#   --template-base URL       where the CloudFormation templates are downloaded from (default:
#                             $ATGLANCE_FILES_URL/integrations/aws/<version>, else the public
#                             GitHub repository; the console wizard passes its own setting)
#   --security-scanning       also attach the AWS managed SecurityAudit policy (read-only) to
#                             AtGlanceReader, for the console's security scanner (opt-in)
#   --revoke                  remove what this script created
#
# Only read access is granted: AtGlanceReader has ViewOnlyAccess plus a few Describe/List calls,
# AtGlanceHub can list the Organization, read costs and assume AtGlanceReader. With --per-account
# AtGlanceReader reads the costs. --security-scanning adds SecurityAudit, also read-only. Nothing here lets the console read data in your buckets (only the
# cost export files), read secrets or change anything. Running it again is safe.
#
# Exit codes: 0 done, 1 usage or AWS CLI error, 2 not signed in, 3 missing permission.
set -euo pipefail

VERSION="4.1.0"
FILES_URL="${ATGLANCE_FILES_URL:-https://raw.githubusercontent.com/AtGlance-system/atGlance/main}"
TEMPLATE_BASE="${FILES_URL%/}/integrations/aws/$VERSION"
SECURITY_SCANNING=0
EXTERNAL_ID=""
CONSOLE_PRINCIPAL=""
PER_ACCOUNT=0
REGIONS=""
AGG_REGION="${AWS_REGION:-${AWS_DEFAULT_REGION:-}}"
CUR=1
CUR_BUCKET=""
REVOKE=0

# SHA-256 of each template of this version; a download that differs is refused.
declare -A SHA256=(
    [hub-role.yaml]="b6e8664520d29074769d3d00a32fbe92ed5f6df99fa3091f51054ae39b439775"
    [member-role.yaml]="8583cff7c176a5a8b23541d49a4d1afac10b6ddfaf4c44f45e6c73616c2d2cb1"
    [resource-explorer.yaml]="0442bfce6066393bb07279d3048adfa511ed4b8b10ad2c8668372ca00ff60833"
    [data-export.yaml]="c0a4db7e79d9561a152137de90db43ed0d9365fbd9aafda86c2def9107703ec3"
)

say()  { printf '  %s\n' "$*"; }
ok()   { printf '  \033[32mok\033[0m  %s\n' "$*"; }
warn() { printf '  \033[33m!\033[0m   %s\n' "$*" >&2; }
die()  { printf '  \033[31mx\033[0m   %s\n' "$1" >&2; exit "${2:-1}"; }
usage() { sed -n '2,38p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

while [ $# -gt 0 ]; do
    case "$1" in
        --external-id) EXTERNAL_ID="${2:-}"; shift 2 ;;
        --console-principal) CONSOLE_PRINCIPAL="${2:-}"; shift 2 ;;
        --per-account) PER_ACCOUNT=1; shift ;;
        --regions) REGIONS="${2:-}"; shift 2 ;;
        --aggregator-region) AGG_REGION="${2:-}"; shift 2 ;;
        --no-cur) CUR=0; shift ;;
        --cur-bucket) CUR_BUCKET="${2:-}"; shift 2 ;;
        --template-base) TEMPLATE_BASE="${2:-}"; shift 2 ;;
        --security-scanning) SECURITY_SCANNING=1; shift ;;
        --revoke) REVOKE=1; shift ;;
        -h|--help) usage 0 ;;
        *) warn "Unknown option: $1"; usage 1 ;;
    esac
done

command -v aws >/dev/null || die "AWS CLI v2 is not installed. Use AWS CloudShell."
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# --- Pre-flight: nothing below changes anything until every check has passed. ---------------
echo "AtGlance AWS Cloud Connect onboarding $VERSION"
CALLER_JSON="$(aws sts get-caller-identity --output json 2>/dev/null)" || die "Not signed in to AWS. Run 'aws configure' or use AWS CloudShell." 2
ACCOUNT="$(printf '%s' "$CALLER_JSON" | sed -n 's/.*"Account": *"\([0-9]*\)".*/\1/p')"
CALLER_ARN="$(printf '%s' "$CALLER_JSON" | sed -n 's/.*"Arn": *"\([^"]*\)".*/\1/p')"
PARTITION="$(printf '%s' "$CALLER_ARN" | cut -d: -f2)"
ok "Signed in to account $ACCOUNT as $CALLER_ARN"
[ -n "$AGG_REGION" ] || AGG_REGION="$(aws configure get region 2>/dev/null || true)"
[ -n "$AGG_REGION" ] || die "No region. Pass --aggregator-region (for example us-east-1)."

if [ "$REVOKE" -eq 0 ]; then
    [[ "$EXTERNAL_ID" =~ ^[A-Za-z0-9+=,.@:/_-]{16,128}$ ]] || die "--external-id is required: copy it from the console wizard (16 to 128 characters)."
    [[ "$CONSOLE_PRINCIPAL" =~ ^arn:aws[a-z-]*:(iam|sts)::[0-9]{12}:.+ ]] || die "--console-principal is required: the ARN of the console's AWS identity."
fi

ORG_ID=""; ROOT_ID=""; CALL_AS="SELF"
if [ "$PER_ACCOUNT" -eq 0 ]; then
    ORG_JSON="$(aws organizations describe-organization --output json 2>&1)" || {
        case "$ORG_JSON" in
            *AWSOrganizationsNotInUseException*) die "This account is not in an AWS Organization. Run again with --per-account." ;;
            *) die "Cannot read the Organization: ${ORG_JSON##*: }. Run this in the management account, or use --per-account." 3 ;;
        esac
    }
    ORG_ID="$(printf '%s' "$ORG_JSON" | sed -n 's/.*"Id": *"\(o-[a-z0-9]*\)".*/\1/p' | head -n1)"
    MGMT="$(printf '%s' "$ORG_JSON" | sed -n 's/.*"MasterAccountId": *"\([0-9]*\)".*/\1/p')"
    if [ "$MGMT" != "$ACCOUNT" ]; then
        aws organizations list-delegated-administrators --service-principal member.org.stacksets.cloudformation.amazonaws.com \
            --query "DelegatedAdministrators[?Id=='$ACCOUNT'].Id" --output text 2>/dev/null | grep -q "$ACCOUNT" \
            || die "Account $ACCOUNT is not the management account ($MGMT) or a StackSets delegated administrator. Run this there, or use --per-account." 3
        CALL_AS="DELEGATED_ADMIN"
        CUR=0
        warn "Delegated administrator: the cost export must be made in the management account; skipping it (--no-cur)."
    fi
    ok "Organization $ORG_ID (management account $MGMT)"
    aws organizations list-aws-service-access-for-organization --query 'EnabledServicePrincipals[].ServicePrincipal' --output text 2>/dev/null \
        | grep -q member.org.stacksets.cloudformation.amazonaws.com \
        || die "StackSets trusted access is off. Turn it on: CloudFormation > StackSets > Activate trusted access, then run this again." 3
    ok "StackSets trusted access is on"
    ROOT_ID="$(aws organizations list-roots --query 'Roots[0].Id' --output text)"
fi

# Permission simulation for the caller (an SSO role ARN is turned into its IAM role ARN).
SIM_ARN="$CALLER_ARN"
if [[ "$CALLER_ARN" =~ ^arn:([a-z-]+):sts::([0-9]+):assumed-role/([^/]+)/ ]]; then
    SIM_ARN="$(aws iam get-role --role-name "${BASH_REMATCH[3]}" --query Role.Arn --output text 2>/dev/null || true)"
fi
ACTIONS="cloudformation:CreateStack iam:CreateRole iam:PutRolePolicy iam:AttachRolePolicy resource-explorer-2:CreateIndex resource-explorer-2:CreateView"
[ "$PER_ACCOUNT" -eq 0 ] && ACTIONS="$ACTIONS cloudformation:CreateStackSet cloudformation:CreateStackInstances"
[ "$CUR" -eq 1 ] && ACTIONS="$ACTIONS s3:CreateBucket bcm-data-exports:CreateExport"
if [ "$REVOKE" -eq 0 ] && [ -n "$SIM_ARN" ]; then
    # shellcheck disable=SC2086
    DENIED="$(aws iam simulate-principal-policy --policy-source-arn "$SIM_ARN" --action-names $ACTIONS \
        --query "EvaluationResults[?EvalDecision!='allowed'].EvalActionName" --output text 2>/dev/null || echo "?")"
    if [ "$DENIED" = "?" ]; then
        warn "Could not simulate your permissions; going on (CloudFormation stops on the first missing one)."
    elif [ -n "$DENIED" ] && [ "$DENIED" != "None" ]; then
        die "You are missing: $DENIED. Ask for AdministratorAccess (or these actions) in account $ACCOUNT." 3
    else
        ok "You have the permissions this script needs"
    fi
fi

if [ -z "$REGIONS" ]; then
    REGIONS="$(aws ec2 describe-regions --query 'Regions[].RegionName' --output text | tr '\t' ',')"
fi
case ",$REGIONS," in *",$AGG_REGION,"*) ;; *) REGIONS="$REGIONS,$AGG_REGION" ;; esac
# Where Resource Explorer collects every region: an account has one aggregator, so use it if it is there.
RE_REGION="$(aws resource-explorer-2 list-indexes --region "$AGG_REGION" --type AGGREGATOR --query 'Indexes[0].Region' --output text 2>/dev/null || true)"
case "$RE_REGION" in ""|None) RE_REGION="$AGG_REGION" ;; esac
case ",$REGIONS," in *",$RE_REGION,"*) ;; *) REGIONS="$REGIONS,$RE_REGION" ;; esac
[ "$RE_REGION" = "$AGG_REGION" ] || warn "Resource Explorer already collects every region in $RE_REGION: that is the aggregator region."
ok "Regions: $REGIONS (aggregator $RE_REGION)"

# --- Helpers ----------------------------------------------------------------------------------
fetch() {
    local f="$1"
    curl -fsSL "$TEMPLATE_BASE/$f" -o "$WORK/$f" || die "Cannot download $TEMPLATE_BASE/$f"
    echo "${SHA256[$f]}  $WORK/$f" | sha256sum -c --quiet - 2>/dev/null || die "Checksum mismatch for $f: do not use it."
}

stack_exists() { aws cloudformation describe-stacks --region "$2" --stack-name "$1" >/dev/null 2>&1; }

# deploy STACK REGION TEMPLATE PARAMS... (create, or update when it exists; "no updates" is fine)
deploy() {
    local name="$1" region="$2" tpl="$3"; shift 3
    local out
    out="$(aws cloudformation deploy --region "$region" --stack-name "$name" --template-file "$WORK/$tpl" \
        --capabilities CAPABILITY_NAMED_IAM --no-fail-on-empty-changeset --parameter-overrides "$@" 2>&1)" \
        || die "Stack $name in $region failed: $(printf '%s' "$out" | tail -n 2)"
    ok "Stack $name ($region)"
}

output() { aws cloudformation describe-stacks --region "$2" --stack-name "$1" --query "Stacks[0].Outputs[?OutputKey=='$3'].OutputValue" --output text; }

re_exists() { aws resource-explorer-2 get-index --region "$1" >/dev/null 2>&1; }

# The "atglance" view in the aggregator region ("" when there is none).
our_view() { aws resource-explorer-2 list-views --region "$RE_REGION" --query "Views[?contains(@, ':view/atglance/')] | [0]" --output text 2>/dev/null | grep '^arn:' || true; }

# Resource Explorer was on before this script: give the console the index and the view it reads.
adopt_aggregator() {
    local index out
    index="$(aws resource-explorer-2 get-index --region "$RE_REGION" --query '[Type,Arn]' --output text)"
    if [ "${index%%[[:space:]]*}" != "AGGREGATOR" ]; then
        out="$(aws resource-explorer-2 update-index-type --region "$RE_REGION" --type AGGREGATOR --arn "${index##*[[:space:]]}" 2>&1)" \
            || die "Cannot make $RE_REGION the Resource Explorer aggregator region: $(printf '%s' "$out" | tail -n 1)"
        ok "Resource Explorer in $RE_REGION now collects every region"
    fi
    if [ -n "$(our_view)" ]; then
        ok "Resource Explorer view atglance ($RE_REGION)"
        return
    fi
    out="$(aws resource-explorer-2 create-view --region "$RE_REGION" --view-name atglance --included-properties Name=tags --tags managed-by=atglance 2>&1)" \
        || die "Cannot create the Resource Explorer view in $RE_REGION: $(printf '%s' "$out" | tail -n 1)"
    ok "Resource Explorer view atglance created ($RE_REGION)"
}

# wait_rollout NAME OPERATION (up to 10 minutes; then it keeps running in the background)
wait_rollout() {
    local i state=RUNNING
    for i in $(seq 1 60); do
        state="$(aws cloudformation describe-stack-set-operation --stack-set-name "$1" --operation-id "$2" --call-as "$CALL_AS" \
            --query StackSetOperation.Status --output text 2>/dev/null || echo UNKNOWN)"
        case "$state" in RUNNING|QUEUED) sleep 10 ;; *) break ;; esac
    done
    ROLLOUT="$state"
}

# stackset NAME TEMPLATE REGIONS PARAMS... (create or update, then roll out to every member account)
stackset() {
    local name="$1" tpl="$2" regions="$3" out failed; shift 3
    local prefs="FailureToleranceCount=100,MaxConcurrentCount=10,RegionConcurrencyType=PARALLEL"
    if aws cloudformation describe-stack-set --stack-set-name "$name" --call-as "$CALL_AS" >/dev/null 2>&1; then
        out="$(aws cloudformation update-stack-set --stack-set-name "$name" --call-as "$CALL_AS" --template-body "file://$WORK/$tpl" \
            --capabilities CAPABILITY_NAMED_IAM --operation-preferences "$prefs" --parameters "$@" --query OperationId --output text 2>&1)" \
            || die "StackSet $name: cannot update it: $(printf '%s' "$out" | tail -n 1)"
        say "Updating StackSet $name in the member accounts"
        wait_rollout "$name" "$out"
    else
        aws cloudformation create-stack-set --stack-set-name "$name" --call-as "$CALL_AS" --template-body "file://$WORK/$tpl" \
            --capabilities CAPABILITY_NAMED_IAM --permission-model SERVICE_MANAGED \
            --auto-deployment Enabled=true,RetainStacksOnAccountRemoval=false --parameters "$@" >/dev/null \
            || die "StackSet $name failed"
    fi
    # shellcheck disable=SC2046
    out="$(aws cloudformation create-stack-instances --stack-set-name "$name" --call-as "$CALL_AS" \
        --deployment-targets "OrganizationalUnitIds=$ROOT_ID" --regions $(echo "$regions" | tr ',' ' ') \
        --operation-preferences "$prefs" --query OperationId --output text 2>&1)" \
        || die "StackSet $name: cannot deploy to the member accounts: $(printf '%s' "$out" | tail -n 1). Fix it, then run this again."
    say "Rolling out StackSet $name to every member account (up to 10 minutes)"
    wait_rollout "$name" "$out"
    failed="$(aws cloudformation list-stack-instances --stack-set-name "$name" --call-as "$CALL_AS" \
        --filters Name=DETAILED_STATUS,Values=FAILED --query 'Summaries[].[Account,Region]' --output text 2>/dev/null || echo '?')"
    if [ "$failed" = "?" ]; then
        warn "StackSet $name: could not list the accounts it failed in. Check it in CloudFormation > StackSets."
    elif [ -n "$failed" ] && [ "$failed" != "None" ]; then
        warn "StackSet $name FAILED in: $(printf '%s' "$failed" | tr '\t\n' '/ '). See the reason in CloudFormation > StackSets > $name > Stack instances."
    elif [ "$ROLLOUT" = "SUCCEEDED" ]; then
        ok "StackSet $name (every member account)"
    else
        warn "StackSet $name: the rollout is $ROLLOUT. Check it in CloudFormation > StackSets > $name > Operations."
    fi
}

# --- Revoke -----------------------------------------------------------------------------------
if [ "$REVOKE" -eq 1 ]; then
    if ! stack_exists AtGlanceResourceExplorer "$RE_REGION"; then
        VIEW="$(our_view)"
        [ -z "$VIEW" ] || { aws resource-explorer-2 delete-view --region "$RE_REGION" --view-arn "$VIEW" >/dev/null && ok "Deleted the Resource Explorer view atglance ($RE_REGION)"; }
    fi
    for r in $(echo "$REGIONS" | tr ',' ' '); do
        stack_exists AtGlanceResourceExplorer "$r" && aws cloudformation delete-stack --region "$r" --stack-name AtGlanceResourceExplorer && ok "Deleting AtGlanceResourceExplorer ($r)"
    done
    for s in AtGlanceReader AtGlanceHub AtGlanceDataExport; do
        for r in "$AGG_REGION" us-east-1; do
            stack_exists "$s" "$r" && aws cloudformation delete-stack --region "$r" --stack-name "$s" && ok "Deleting $s ($r)"
        done
    done
    if [ "$PER_ACCOUNT" -eq 0 ]; then
        for ss in AtGlanceReader AtGlanceResourceExplorer; do
            aws cloudformation delete-stack-instances --stack-set-name "$ss" --call-as "$CALL_AS" --deployment-targets "OrganizationalUnitIds=$ROOT_ID" \
                --regions $(echo "$REGIONS" | tr ',' ' ') --no-retain-stacks >/dev/null 2>&1 && ok "Deleting StackSet instances of $ss (delete the StackSet when they are gone)" || true
        done
    fi
    say "The cost export bucket is kept (DeletionPolicy Retain): delete it yourself when you no longer need the files."
    exit 0
fi

# --- Deploy -----------------------------------------------------------------------------------
for f in hub-role.yaml member-role.yaml resource-explorer.yaml data-export.yaml; do fetch "$f"; done
ok "Templates downloaded and checked"
SCAN_PARAM="SecurityScanning=false"
if [ "$SECURITY_SCANNING" -eq 1 ]; then SCAN_PARAM="SecurityScanning=true"; ok "Security scanning: AtGlanceReader also gets SecurityAudit (read-only)"; fi

CUR_PREFIX="atglance"; CUR_EXPORT="atglance-cur"
if [ "$CUR" -eq 1 ]; then
    if stack_exists AtGlanceDataExport us-east-1; then
        CUR_BUCKET="$(output AtGlanceDataExport us-east-1 BucketName)"
    else
        [ -n "$CUR_BUCKET" ] || CUR_BUCKET="atglance-cur-$ACCOUNT-$(head -c 4 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    fi
    deploy AtGlanceDataExport us-east-1 data-export.yaml "BucketName=$CUR_BUCKET" "Prefix=$CUR_PREFIX" "ExportName=$CUR_EXPORT"
fi

if [ "$PER_ACCOUNT" -eq 1 ]; then
    READER_TRUST="$CONSOLE_PRINCIPAL"
    READER_COSTS=("SingleAccount=true" "CurBucket=$CUR_BUCKET")   # no AtGlanceHub to read the costs
else
    deploy AtGlanceHub "$AGG_REGION" hub-role.yaml "ExternalId=$EXTERNAL_ID" "ConsolePrincipal=$CONSOLE_PRINCIPAL" "CurBucket=$CUR_BUCKET"
    READER_TRUST="arn:$PARTITION:iam::$ACCOUNT:role/AtGlanceHub"
    READER_COSTS=()
fi

# AtGlanceReader in this account (StackSets never deploy to the management account).
deploy AtGlanceReader "$AGG_REGION" member-role.yaml "ExternalId=$EXTERNAL_ID" "TrustedPrincipal=$READER_TRUST" "$SCAN_PARAM" ${READER_COSTS[@]+"${READER_COSTS[@]}"}

# Resource Explorer in this account: skip regions where it is already on.
for r in $(echo "$REGIONS" | tr ',' ' '); do
    if re_exists "$r" && ! stack_exists AtGlanceResourceExplorer "$r"; then
        if [ "$r" = "$RE_REGION" ]; then adopt_aggregator; else say "Resource Explorer is already on in $r: kept as it is."; fi
        continue
    fi
    deploy AtGlanceResourceExplorer "$r" resource-explorer.yaml "AggregatorRegion=$RE_REGION"
done

if [ "$PER_ACCOUNT" -eq 0 ]; then
    stackset AtGlanceReader member-role.yaml "$AGG_REGION" \
        "ParameterKey=ExternalId,ParameterValue=$EXTERNAL_ID" "ParameterKey=TrustedPrincipal,ParameterValue=$READER_TRUST" \
        "ParameterKey=SecurityScanning,ParameterValue=${SCAN_PARAM#SecurityScanning=}"
    stackset AtGlanceResourceExplorer resource-explorer.yaml "$REGIONS" "ParameterKey=AggregatorRegion,ParameterValue=$RE_REGION"
fi

echo
echo "Done. Enter these values in the console (Cloud Connections > Add a connection > AWS):"
if [ "$PER_ACCOUNT" -eq 1 ]; then
    echo "  MODE=account"
    echo "  ACCOUNT_ID=$ACCOUNT"
    echo "  READER_ROLE_ARN=arn:$PARTITION:iam::$ACCOUNT:role/AtGlanceReader"
else
    echo "  MODE=organization"
    echo "  ORG_ID=$ORG_ID"
    echo "  HUB_ROLE_ARN=arn:$PARTITION:iam::$ACCOUNT:role/AtGlanceHub"
fi
echo "  EXTERNAL_ID=$EXTERNAL_ID"
echo "  AGGREGATOR_REGION=$RE_REGION"
[ "$SECURITY_SCANNING" -eq 1 ] && echo "  SECURITY_SCANNING=on"
if [ "$CUR" -eq 1 ]; then
    echo "  CUR_BUCKET=$CUR_BUCKET"
    echo "  CUR_PREFIX=$CUR_PREFIX"
    echo "  CUR_EXPORT=$CUR_EXPORT"
    echo "The first cost files arrive within 24 hours."
fi
