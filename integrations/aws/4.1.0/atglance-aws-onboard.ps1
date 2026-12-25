<#
.SYNOPSIS
AtGlance AWS Cloud Connect: onboarding (premium feature cloud_connect_aws, console 4.0.0+).

.DESCRIPTION
Gives the AtGlance Management Console read-only access to an AWS Organization or one account.
Run it in AWS CloudShell (pwsh), or anywhere with PowerShell 7 and AWS CLI v2 signed in to the
management account (or a CloudFormation StackSets delegated administrator account), or to the one
account. It does the same as atglance-aws-onboard.sh.

  ./atglance-aws-onboard.ps1 -ExternalId ID -ConsolePrincipal ARN
                          organization: AtGlanceHub here, AtGlanceReader in every account
  ./atglance-aws-onboard.ps1 -ExternalId ID -ConsolePrincipal ARN -PerAccount
                          this account only: AtGlanceReader trusts the console directly
  ./atglance-aws-onboard.ps1 -Revoke [-PerAccount]
                          deletes the AtGlance stacks and StackSets (the cost bucket stays)

Only read access is granted: AtGlanceReader has ViewOnlyAccess plus a few Describe/List calls,
AtGlanceHub can list the Organization, read costs and assume AtGlanceReader. Nothing here lets the
console read data in your buckets, read secrets or change anything. Running it again is safe.

-SecurityScanning also attaches the AWS managed SecurityAudit policy (read-only) to AtGlanceReader,
for the console's security scanner (opt-in). -TemplateBase URL: where the templates are downloaded
from (default: $env:ATGLANCE_FILES_URL/integrations/aws/<version>, else the public GitHub repository).

Exit codes: 0 done, 1 usage or AWS CLI error, 2 not signed in, 3 missing permission.
#>
[CmdletBinding()]
param(
    [string]$ExternalId = '',
    [string]$ConsolePrincipal = '',
    [switch]$PerAccount,
    [string]$Regions = '',
    [string]$AggregatorRegion = '',
    [switch]$NoCur,
    [string]$CurBucket = '',
    [string]$TemplateBase = '',
    [switch]$SecurityScanning,
    [switch]$Revoke
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

$Version = '4.1.0'
if (-not $TemplateBase) {
    $filesUrl = if ($env:ATGLANCE_FILES_URL) { $env:ATGLANCE_FILES_URL } else { 'https://raw.githubusercontent.com/AtGlance-system/atGlance/main' }
    $TemplateBase = $filesUrl.TrimEnd('/') + "/integrations/aws/$Version"
}

$Sha256 = @{
    'hub-role.yaml'          = 'b6e8664520d29074769d3d00a32fbe92ed5f6df99fa3091f51054ae39b439775'
    'member-role.yaml'       = '8583cff7c176a5a8b23541d49a4d1afac10b6ddfaf4c44f45e6c73616c2d2cb1'
    'resource-explorer.yaml' = '0442bfce6066393bb07279d3048adfa511ed4b8b10ad2c8668372ca00ff60833'
    'data-export.yaml'       = 'c0a4db7e79d9561a152137de90db43ed0d9365fbd9aafda86c2def9107703ec3'
}

function Ok([string]$m) { Write-Host "  ok  $m" -ForegroundColor Green }
function Warn([string]$m) { Write-Host "  !   $m" -ForegroundColor Yellow }
function Die([string]$m, [int]$code = 1) { Write-Host "  x   $m" -ForegroundColor Red; exit $code }

# The program itself: PowerShell ignores case, so "& aws" inside the function Aws would call the function.
$AwsCli = (Get-Command aws -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
if (-not $AwsCli) { Die 'AWS CLI v2 is not installed. Use AWS CloudShell.' }

# Runs the AWS CLI; returns @{ ok; out } and never throws.
function Aws([string[]]$a) {
    $out = & $AwsCli @a 2>&1 | Out-String
    return @{ ok = ($LASTEXITCODE -eq 0); out = $out.Trim() }
}

$Work = Join-Path ([IO.Path]::GetTempPath()) ("atglance-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $Work | Out-Null

try {
    # --- Pre-flight: nothing below changes anything until every check has passed. -------------
    Write-Host "AtGlance AWS Cloud Connect onboarding $Version"
    $r = Aws @('sts', 'get-caller-identity', '--output', 'json')
    if (-not $r.ok) { Die "Not signed in to AWS. Run 'aws configure' or use AWS CloudShell." 2 }
    $caller = $r.out | ConvertFrom-Json
    $Account = $caller.Account
    $Partition = $caller.Arn.Split(':')[1]
    Ok "Signed in to account $Account as $($caller.Arn)"
    if (-not $AggregatorRegion) { $AggregatorRegion = $env:AWS_REGION }
    if (-not $AggregatorRegion) { $AggregatorRegion = $env:AWS_DEFAULT_REGION }
    if (-not $AggregatorRegion) { $AggregatorRegion = (Aws @('configure', 'get', 'region')).out }
    if (-not $AggregatorRegion) { Die 'No region. Pass -AggregatorRegion (for example us-east-1).' }

    if (-not $Revoke) {
        if ($ExternalId -notmatch '^[A-Za-z0-9+=,.@:/_-]{16,128}$') { Die '-ExternalId is required: copy it from the console wizard (16 to 128 characters).' }
        if ($ConsolePrincipal -notmatch '^arn:aws[a-z-]*:(iam|sts)::\d{12}:.+') { Die "-ConsolePrincipal is required: the ARN of the console's AWS identity." }
    }

    $Cur = -not $NoCur
    $OrgId = ''; $RootId = ''; $CallAs = 'SELF'
    if (-not $PerAccount) {
        $r = Aws @('organizations', 'describe-organization', '--output', 'json')
        if (-not $r.ok) {
            if ($r.out -match 'AWSOrganizationsNotInUseException') { Die 'This account is not in an AWS Organization. Run again with -PerAccount.' }
            Die "Cannot read the Organization: $($r.out). Run this in the management account, or use -PerAccount." 3
        }
        $org = ($r.out | ConvertFrom-Json).Organization
        $OrgId = $org.Id
        if ($org.MasterAccountId -ne $Account) {
            $d = Aws @('organizations', 'list-delegated-administrators', '--service-principal', 'member.org.stacksets.cloudformation.amazonaws.com', '--query', "DelegatedAdministrators[?Id=='$Account'].Id", '--output', 'text')
            if (-not ($d.ok -and $d.out -match $Account)) { Die "Account $Account is not the management account ($($org.MasterAccountId)) or a StackSets delegated administrator. Run this there, or use -PerAccount." 3 }
            $CallAs = 'DELEGATED_ADMIN'
            $Cur = $false
            Warn 'Delegated administrator: the cost export must be made in the management account; skipping it (-NoCur).'
        }
        Ok "Organization $OrgId (management account $($org.MasterAccountId))"
        $s = Aws @('organizations', 'list-aws-service-access-for-organization', '--query', 'EnabledServicePrincipals[].ServicePrincipal', '--output', 'text')
        if (-not ($s.out -match 'member\.org\.stacksets\.cloudformation\.amazonaws\.com')) { Die 'StackSets trusted access is off. Turn it on: CloudFormation > StackSets > Activate trusted access, then run this again.' 3 }
        Ok 'StackSets trusted access is on'
        $RootId = (Aws @('organizations', 'list-roots', '--query', 'Roots[0].Id', '--output', 'text')).out
    }

    # Permission simulation for the caller (an SSO role ARN is turned into its IAM role ARN).
    $simArn = $caller.Arn
    if ($caller.Arn -match '^arn:[a-z-]+:sts::\d+:assumed-role/([^/]+)/') {
        $simArn = (Aws @('iam', 'get-role', '--role-name', $Matches[1], '--query', 'Role.Arn', '--output', 'text')).out
    }
    $actions = @('cloudformation:CreateStack', 'iam:CreateRole', 'iam:PutRolePolicy', 'iam:AttachRolePolicy', 'resource-explorer-2:CreateIndex', 'resource-explorer-2:CreateView')
    if (-not $PerAccount) { $actions += @('cloudformation:CreateStackSet', 'cloudformation:CreateStackInstances') }
    if ($Cur) { $actions += @('s3:CreateBucket', 'bcm-data-exports:CreateExport') }
    if (-not $Revoke -and $simArn) {
        $sim = Aws (@('iam', 'simulate-principal-policy', '--policy-source-arn', $simArn, '--action-names') + $actions + @('--query', "EvaluationResults[?EvalDecision!='allowed'].EvalActionName", '--output', 'text'))
        if (-not $sim.ok) { Warn 'Could not simulate your permissions; going on (CloudFormation stops on the first missing one).' }
        elseif ($sim.out -and $sim.out -ne 'None') { Die "You are missing: $($sim.out). Ask for AdministratorAccess (or these actions) in account $Account." 3 }
        else { Ok 'You have the permissions this script needs' }
    }

    if (-not $Regions) { $Regions = ((Aws @('ec2', 'describe-regions', '--query', 'Regions[].RegionName', '--output', 'text')).out -split '\s+') -join ',' }
    $RegionList = @($Regions.Split(',') | Where-Object { $_ })
    if ($RegionList -notcontains $AggregatorRegion) { $RegionList += $AggregatorRegion }
    # Where Resource Explorer collects every region: an account has one aggregator, so use it if it is there.
    $agg = Aws @('resource-explorer-2', 'list-indexes', '--region', $AggregatorRegion, '--type', 'AGGREGATOR', '--query', 'Indexes[0].Region', '--output', 'text')
    $ReRegion = if ($agg.ok -and $agg.out -and $agg.out -ne 'None') { $agg.out } else { $AggregatorRegion }
    if ($RegionList -notcontains $ReRegion) { $RegionList += $ReRegion }
    if ($ReRegion -ne $AggregatorRegion) { Warn "Resource Explorer already collects every region in ${ReRegion}: that is the aggregator region." }
    Ok "Regions: $($RegionList -join ',') (aggregator $ReRegion)"

    # --- Helpers ------------------------------------------------------------------------------
    function Fetch([string]$f) {
        $dest = Join-Path $Work $f
        try { Invoke-WebRequest -Uri "$TemplateBase/$f" -OutFile $dest -UseBasicParsing } catch { Die "Cannot download $TemplateBase/$f" }
        if ((Get-FileHash $dest -Algorithm SHA256).Hash -ne $Sha256[$f].ToUpper()) { Die "Checksum mismatch for ${f}: do not use it." }
    }
    function StackExists([string]$name, [string]$region) { (Aws @('cloudformation', 'describe-stacks', '--region', $region, '--stack-name', $name)).ok }
    function Deploy([string]$name, [string]$region, [string]$tpl, [string[]]$params) {
        $d = Aws (@('cloudformation', 'deploy', '--region', $region, '--stack-name', $name, '--template-file', (Join-Path $Work $tpl),
                '--capabilities', 'CAPABILITY_NAMED_IAM', '--no-fail-on-empty-changeset', '--parameter-overrides') + $params)
        if (-not $d.ok) { Die "Stack $name in $region failed: $(($d.out -split "`n" | Select-Object -Last 2) -join ' ')" }
        Ok "Stack $name ($region)"
    }
    function Output([string]$name, [string]$region, [string]$key) {
        (Aws @('cloudformation', 'describe-stacks', '--region', $region, '--stack-name', $name, '--query', "Stacks[0].Outputs[?OutputKey=='$key'].OutputValue", '--output', 'text')).out
    }
    # The "atglance" view in the aggregator region ('' when there is none).
    function OurView {
        $v = Aws @('resource-explorer-2', 'list-views', '--region', $ReRegion, '--query', "Views[?contains(@, ':view/atglance/')] | [0]", '--output', 'text')
        if ($v.ok -and $v.out -like 'arn:*') { return $v.out }
        return ''
    }
    # Resource Explorer was on before this script: give the console the index and the view it reads.
    function AdoptAggregator {
        $index = "$((Aws @('resource-explorer-2', 'get-index', '--region', $ReRegion, '--query', '[Type,Arn]', '--output', 'text')).out)" -split '\s+'
        if ($index[0] -ne 'AGGREGATOR') {
            $u = Aws @('resource-explorer-2', 'update-index-type', '--region', $ReRegion, '--type', 'AGGREGATOR', '--arn', $index[-1])
            if (-not $u.ok) { Die "Cannot make $ReRegion the Resource Explorer aggregator region: $($u.out)" }
            Ok "Resource Explorer in $ReRegion now collects every region"
        }
        if (OurView) { Ok "Resource Explorer view atglance ($ReRegion)"; return }
        $n = Aws @('resource-explorer-2', 'create-view', '--region', $ReRegion, '--view-name', 'atglance', '--included-properties', 'Name=tags', '--tags', 'managed-by=atglance')
        if (-not $n.ok) { Die "Cannot create the Resource Explorer view in ${ReRegion}: $($n.out)" }
        Ok "Resource Explorer view atglance created ($ReRegion)"
    }
    # Up to 10 minutes; then it keeps running in the background. Returns the operation's status.
    function WaitRollout([string]$name, [string]$operation) {
        $state = 'RUNNING'
        for ($i = 0; $i -lt 60; $i++) {
            $q = Aws @('cloudformation', 'describe-stack-set-operation', '--stack-set-name', $name, '--operation-id', $operation, '--call-as', $CallAs, '--query', 'StackSetOperation.Status', '--output', 'text')
            $state = if ($q.ok) { "$($q.out)".Trim() } else { 'UNKNOWN' }
            if ($state -notin 'RUNNING', 'QUEUED') { break }
            Start-Sleep -Seconds 10
        }
        return $state
    }
    # Create or update, then roll out to every member account.
    function StackSet([string]$name, [string]$tpl, [string[]]$regions, [string[]]$params) {
        $body = 'file://' + (Join-Path $Work $tpl)
        $prefs = 'FailureToleranceCount=100,MaxConcurrentCount=10,RegionConcurrencyType=PARALLEL'
        if ((Aws @('cloudformation', 'describe-stack-set', '--stack-set-name', $name, '--call-as', $CallAs)).ok) {
            $u = Aws (@('cloudformation', 'update-stack-set', '--stack-set-name', $name, '--call-as', $CallAs, '--template-body', $body, '--capabilities', 'CAPABILITY_NAMED_IAM',
                    '--operation-preferences', $prefs, '--query', 'OperationId', '--output', 'text', '--parameters') + $params)
            if (-not $u.ok) { Die "StackSet ${name}: cannot update it: $($u.out)" }
            Write-Host "  Updating StackSet $name in the member accounts"
            WaitRollout $name ("$($u.out)".Trim()) | Out-Null
        } else {
            $c = Aws (@('cloudformation', 'create-stack-set', '--stack-set-name', $name, '--call-as', $CallAs, '--template-body', $body, '--capabilities', 'CAPABILITY_NAMED_IAM',
                    '--permission-model', 'SERVICE_MANAGED', '--auto-deployment', 'Enabled=true,RetainStacksOnAccountRemoval=false', '--parameters') + $params)
            if (-not $c.ok) { Die "StackSet $name failed: $($c.out)" }
        }
        $i = Aws (@('cloudformation', 'create-stack-instances', '--stack-set-name', $name, '--call-as', $CallAs, '--deployment-targets', "OrganizationalUnitIds=$RootId", '--regions') + $regions +
            @('--operation-preferences', $prefs, '--query', 'OperationId', '--output', 'text'))
        if (-not $i.ok) { Die "StackSet ${name}: cannot deploy to the member accounts: $($i.out). Fix it, then run this again." }
        Write-Host "  Rolling out StackSet $name to every member account (up to 10 minutes)"
        $state = WaitRollout $name ("$($i.out)".Trim())
        $f = Aws @('cloudformation', 'list-stack-instances', '--stack-set-name', $name, '--call-as', $CallAs, '--filters', 'Name=DETAILED_STATUS,Values=FAILED', '--query', 'Summaries[].[Account,Region]', '--output', 'text')
        $failed = "$($f.out)".Trim()
        if (-not $f.ok) { Warn "StackSet ${name}: could not list the accounts it failed in. Check it in CloudFormation > StackSets." }
        elseif ($failed -and $failed -ne 'None') { Warn "StackSet $name FAILED in: $(($failed -replace "`t", '/') -replace '\r?\n', ' '). See the reason in CloudFormation > StackSets > $name > Stack instances." }
        elseif ($state -eq 'SUCCEEDED') { Ok "StackSet $name (every member account)" }
        else { Warn "StackSet ${name}: the rollout is $state. Check it in CloudFormation > StackSets > $name > Operations." }
    }

    # --- Revoke -------------------------------------------------------------------------------
    if ($Revoke) {
        if (-not (StackExists 'AtGlanceResourceExplorer' $ReRegion)) {
            $view = OurView
            if ($view -and (Aws @('resource-explorer-2', 'delete-view', '--region', $ReRegion, '--view-arn', $view)).ok) { Ok "Deleted the Resource Explorer view atglance ($ReRegion)" }
        }
        foreach ($rg in $RegionList) {
            if (StackExists 'AtGlanceResourceExplorer' $rg) { Aws @('cloudformation', 'delete-stack', '--region', $rg, '--stack-name', 'AtGlanceResourceExplorer') | Out-Null; Ok "Deleting AtGlanceResourceExplorer ($rg)" }
        }
        foreach ($s in 'AtGlanceReader', 'AtGlanceHub', 'AtGlanceDataExport') {
            foreach ($rg in ($AggregatorRegion, 'us-east-1' | Select-Object -Unique)) {
                if (StackExists $s $rg) { Aws @('cloudformation', 'delete-stack', '--region', $rg, '--stack-name', $s) | Out-Null; Ok "Deleting $s ($rg)" }
            }
        }
        if (-not $PerAccount) {
            foreach ($ss in 'AtGlanceReader', 'AtGlanceResourceExplorer') {
                $d = Aws (@('cloudformation', 'delete-stack-instances', '--stack-set-name', $ss, '--call-as', $CallAs, '--deployment-targets', "OrganizationalUnitIds=$RootId", '--regions') + $RegionList + @('--no-retain-stacks'))
                if ($d.ok) { Ok "Deleting StackSet instances of $ss (delete the StackSet when they are gone)" }
            }
        }
        Write-Host '  The cost export bucket is kept (DeletionPolicy Retain): delete it yourself when you no longer need the files.'
        exit 0
    }

    # --- Deploy -------------------------------------------------------------------------------
    foreach ($f in 'hub-role.yaml', 'member-role.yaml', 'resource-explorer.yaml', 'data-export.yaml') { Fetch $f }
    Ok 'Templates downloaded and checked'

    $CurPrefix = 'atglance'; $CurExport = 'atglance-cur'
    if ($Cur) {
        if (StackExists 'AtGlanceDataExport' 'us-east-1') { $CurBucket = Output 'AtGlanceDataExport' 'us-east-1' 'BucketName' }
        elseif (-not $CurBucket) { $CurBucket = "atglance-cur-$Account-" + -join ((1..8) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) }) }
        Deploy 'AtGlanceDataExport' 'us-east-1' 'data-export.yaml' @("BucketName=$CurBucket", "Prefix=$CurPrefix", "ExportName=$CurExport")
    }

    if ($PerAccount) {
        $ReaderTrust = $ConsolePrincipal
        $ReaderCosts = @('SingleAccount=true', "CurBucket=$CurBucket")   # no AtGlanceHub to read the costs
    } else {
        Deploy 'AtGlanceHub' $AggregatorRegion 'hub-role.yaml' @("ExternalId=$ExternalId", "ConsolePrincipal=$ConsolePrincipal", "CurBucket=$CurBucket")
        $ReaderTrust = "arn:${Partition}:iam::${Account}:role/AtGlanceHub"
        $ReaderCosts = @()
    }

    # AtGlanceReader in this account (StackSets never deploy to the management account).
    $ScanValue = if ($SecurityScanning) { 'true' } else { 'false' }
    if ($SecurityScanning) { Ok 'Security scanning: AtGlanceReader also gets SecurityAudit (read-only)' }
    Deploy 'AtGlanceReader' $AggregatorRegion 'member-role.yaml' (@("ExternalId=$ExternalId", "TrustedPrincipal=$ReaderTrust", "SecurityScanning=$ScanValue") + $ReaderCosts)

    # Resource Explorer in this account: skip regions where it is already on.
    foreach ($rg in $RegionList) {
        if ((Aws @('resource-explorer-2', 'get-index', '--region', $rg)).ok -and -not (StackExists 'AtGlanceResourceExplorer' $rg)) {
            if ($rg -eq $ReRegion) { AdoptAggregator } else { Write-Host "  Resource Explorer is already on in ${rg}: kept as it is." }
            continue
        }
        Deploy 'AtGlanceResourceExplorer' $rg 'resource-explorer.yaml' @("AggregatorRegion=$ReRegion")
    }

    if (-not $PerAccount) {
        StackSet 'AtGlanceReader' 'member-role.yaml' @($AggregatorRegion) @("ParameterKey=ExternalId,ParameterValue=$ExternalId", "ParameterKey=TrustedPrincipal,ParameterValue=$ReaderTrust", "ParameterKey=SecurityScanning,ParameterValue=$ScanValue")
        StackSet 'AtGlanceResourceExplorer' 'resource-explorer.yaml' $RegionList @("ParameterKey=AggregatorRegion,ParameterValue=$ReRegion")
    }

    Write-Host ''
    Write-Host 'Done. Enter these values in the console (Cloud Connections > Add a connection > AWS):'
    if ($PerAccount) {
        Write-Host '  MODE=account'
        Write-Host "  ACCOUNT_ID=$Account"
        Write-Host "  READER_ROLE_ARN=arn:${Partition}:iam::${Account}:role/AtGlanceReader"
    } else {
        Write-Host '  MODE=organization'
        Write-Host "  ORG_ID=$OrgId"
        Write-Host "  HUB_ROLE_ARN=arn:${Partition}:iam::${Account}:role/AtGlanceHub"
    }
    Write-Host "  EXTERNAL_ID=$ExternalId"
    Write-Host "  AGGREGATOR_REGION=$ReRegion"
    if ($SecurityScanning) { Write-Host '  SECURITY_SCANNING=on' }
    if ($Cur) {
        Write-Host "  CUR_BUCKET=$CurBucket"
        Write-Host "  CUR_PREFIX=$CurPrefix"
        Write-Host "  CUR_EXPORT=$CurExport"
        Write-Host 'The first cost files arrive within 24 hours.'
    }
} finally {
    Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
}
