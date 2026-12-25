<#
AtGlance Google Cloud Connect: onboarding (premium feature cloud_connect_gcp, console 4.0.0+).

Gives the AtGlance Management Console read-only access to a Google Cloud organization, a folder or
one project. Run it in Cloud Shell (pwsh), or anywhere with PowerShell 7 and gcloud signed in as a
user who can set IAM policy on that scope and create service accounts in the host project.

  ./atglance-gcp-onboard.ps1 -Jwks B64 -Issuer URL      workload identity (recommended)
  ./atglance-gcp-onboard.ps1 -MetadataSa EMAIL          the console runs on Google Cloud as EMAIL
  ./atglance-gcp-onboard.ps1 -SaKey                     a service account key file (not recommended)
  ./atglance-gcp-onboard.ps1 -Revoke                    removes what this script created

Options: -Organization ID | -Folder ID | -Project ID (scope; default: the host project's
organization, else the project), -HostProject P, -BillingProject P -BillingDataset D (optional).

Only read access is granted: roles/cloudasset.viewer and roles/browser on the scope, and, for
costs, BigQuery read access to the billing export dataset only. -SecurityScanning (opt-in) also
grants roles/iam.securityReviewer and roles/viewer on the scope, for the console's security scanner.
Running it again is safe.
Exit codes: 0 done, 1 usage or gcloud error, 2 not signed in, 3 missing permission.
#>
param(
    [string]$Organization = '',
    [string]$Folder = '',
    [string]$Project = '',
    [string]$HostProject = '',
    [string]$Jwks = '',
    [string]$Issuer = '',
    [string]$MetadataSa = '',
    [switch]$SaKey,
    [string]$BillingProject = '',
    [string]$BillingDataset = '',
    [switch]$SecurityScanning,
    [switch]$Revoke
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

$SaName = 'atglance-reader'
$Pool = 'atglance'
$Provider = 'atglance-console'
$Subject = 'atglance-console'
$Roles = @('roles/cloudasset.viewer', 'roles/browser')
# Security scanning (opt-in): read-only security settings; -Revoke always removes them.
$ScanRoles = @('roles/iam.securityReviewer', 'roles/viewer')
if ($SecurityScanning) { $Roles += $ScanRoles }

function Ok([string]$m) { Write-Host "  ok  $m" -ForegroundColor Green }
function Warn([string]$m) { Write-Host "  !   $m" -ForegroundColor Yellow }
function Die([string]$m, [int]$code = 1) { Write-Host "  x   $m" -ForegroundColor Red; exit $code }

# Runs gcloud (or bq); returns @{ ok; out } and never throws.
function G([string[]]$a, [string]$tool = 'gcloud') {
    $out = & $tool @a 2>&1 | Out-String
    return @{ ok = ($LASTEXITCODE -eq 0); out = $out.Trim() }
}

if (-not (Get-Command gcloud -ErrorAction SilentlyContinue)) { Die 'gcloud is not installed. Use Cloud Shell.' }
$Work = Join-Path ([IO.Path]::GetTempPath()) ("atglance-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $Work | Out-Null

try {
    # --- Pre-flight: nothing below changes anything until every check has passed. -------------
    Write-Host 'AtGlance Google Cloud Connect onboarding 4.1.0'
    $account = (G @('config', 'get-value', 'account')).out
    if (-not $account -or $account -match '\(unset\)') { Die "Not signed in to Google Cloud. Run 'gcloud auth login' or use Cloud Shell." 2 }
    $t = G @('auth', 'print-access-token')
    if (-not $t.ok) { Die "Not signed in to Google Cloud. Run 'gcloud auth login'." 2 }
    $Token = $t.out
    Ok "Signed in as $account"
    if (-not $HostProject) { $HostProject = (G @('config', 'get-value', 'project')).out }
    if (-not $HostProject -or $HostProject -match '\(unset\)') { Die "No host project. Pass -HostProject, or run 'gcloud config set project PROJECT'." }
    $n = G @('projects', 'describe', $HostProject, '--format=value(projectNumber)')
    if (-not $n.ok) { Die "Cannot read project ${HostProject}: check the ID and your access." 3 }
    $HostNumber = $n.out
    $SaEmail = "$SaName@$HostProject.iam.gserviceaccount.com"
    Ok "Host project $HostProject ($HostNumber)"

    $modes = @($Jwks, $MetadataSa, $(if ($SaKey) { 'x' } else { '' })) | Where-Object { $_ }
    if (-not $Revoke) {
        if (@($modes).Count -ne 1) { Die 'Choose one sign-in: -Jwks with -Issuer (recommended), -MetadataSa or -SaKey.' }
        if ($Jwks) {
            if ($Issuer -notmatch '^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*)?$') { Die '-Issuer is required with -Jwks: copy it from the console wizard.' }
            try { $jwksJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Jwks)) } catch { $jwksJson = '' }
            if ($jwksJson -notmatch '"keys"') { Die '-Jwks is not a key set: copy the command from the console wizard again.' }
            [IO.File]::WriteAllText((Join-Path $Work 'jwks.json'), $jwksJson)
        }
        if ($MetadataSa -and $MetadataSa -notmatch '^[a-z0-9-]+@[a-z0-9.-]+\.gserviceaccount\.com$') { Die '-MetadataSa is a service account email (name@project.iam.gserviceaccount.com).' }
    }

    if (-not ($Organization + $Folder + $Project)) {
        $anc = (G @('projects', 'get-ancestors', $HostProject, '--format=value(id,type)')).out -split "`n"
        $Organization = ($anc | Where-Object { $_ -match '\sorganization$' } | ForEach-Object { ($_ -split '\s+')[0] } | Select-Object -First 1)
        if (-not $Organization) {
            $Organization = ''
            $Project = $HostProject
            Warn "Project $HostProject is not in an organization: connecting this project only (project mode)."
        }
    }
    if ($Organization) { $Scope = "organizations/$Organization"; $Mode = 'organization' }
    elseif ($Folder) { $Scope = "folders/$Folder"; $Mode = 'folder' }
    else { $Scope = "projects/$Project"; $Mode = 'project' }
    Ok "Scope $Scope"

    # Returns the permissions of $perms the caller does not have on $resource.
    function Missing([string]$resource, [string[]]$perms) {
        try {
            $r = Invoke-RestMethod -Method Post -Uri "https://cloudresourcemanager.googleapis.com/v3/${resource}:testIamPermissions" `
                -Headers @{ Authorization = "Bearer $Token" } -ContentType 'application/json' -Body (@{ permissions = $perms } | ConvertTo-Json)
            $granted = @($r.permissions)
        } catch { $granted = @() }
        return @($perms | Where-Object { $granted -notcontains $_ })
    }
    if (-not $Revoke) {
        $setPolicy = @{ organization = 'resourcemanager.organizations.setIamPolicy'; folder = 'resourcemanager.folders.setIamPolicy'; project = 'resourcemanager.projects.setIamPolicy' }[$Mode]
        $missing = @(Missing $Scope @($setPolicy)) + @(Missing "projects/$HostProject" @('iam.serviceAccounts.create', 'serviceusage.services.enable', 'resourcemanager.projects.get'))
        if ($Jwks) { $missing += @(Missing "projects/$HostProject" @('iam.workloadIdentityPools.create', 'iam.workloadIdentityPoolProviders.create')) }
        if ($missing.Count -gt 0) { Die "You are missing: $($missing -join ' '). Ask for Organization Administrator (or Security Admin) on $Scope and Owner of $HostProject." 3 }
        Ok 'You have the permissions this script needs'
        if ($SaKey) {
            $e = (G @('resource-manager', 'org-policies', 'describe', 'iam.disableServiceAccountKeyCreation', '--effective', '--project', $HostProject, '--format=value(booleanPolicy.enforced)')).out
            if ($e -eq 'True') { Die 'Your organization forbids service account keys (iam.disableServiceAccountKeyCreation). That is good practice: use workload identity (-Jwks) instead.' 3 }
        }
    }

    function Bind([string]$verb, [string]$member, [string]$role) {
        switch ($Mode) {
            'organization' { $a = @('organizations', "$verb-iam-policy-binding", $Organization) }
            'folder' { $a = @('resource-manager', 'folders', "$verb-iam-policy-binding", $Folder) }
            default { $a = @('projects', "$verb-iam-policy-binding", $Project) }
        }
        return (G ($a + @('--member', $member, '--role', $role, '--condition=None', '--quiet'))).ok
    }
    $Principal = "principal://iam.googleapis.com/projects/$HostNumber/locations/global/workloadIdentityPools/$Pool/subject/$Subject"
    $Audience = "//iam.googleapis.com/projects/$HostNumber/locations/global/workloadIdentityPools/$Pool/providers/$Provider"

    # --- Revoke ------------------------------------------------------------------------------
    if ($Revoke) {
        foreach ($role in ($Roles + $ScanRoles | Select-Object -Unique)) { if (Bind 'remove' "serviceAccount:$SaEmail" $role) { Ok "Removed $role on $Scope" } }
        if ((G @('iam', 'workload-identity-pools', 'delete', $Pool, '--location=global', '--project', $HostProject, '--quiet')).ok) { Ok "Deleted the identity pool $Pool" }
        if ((G @('iam', 'service-accounts', 'delete', $SaEmail, '--project', $HostProject, '--quiet')).ok) { Ok "Deleted $SaEmail" }
        Write-Host '  Done. Bindings on the billing dataset, if any, are removed with the service account.'
        exit 0
    }

    # --- Apply -------------------------------------------------------------------------------
    $services = @('cloudasset.googleapis.com', 'cloudresourcemanager.googleapis.com', 'iam.googleapis.com', 'iamcredentials.googleapis.com', 'sts.googleapis.com', 'cloudbilling.googleapis.com')
    if ($BillingProject) { $services += 'bigquery.googleapis.com' }
    if (-not (G (@('services', 'enable') + $services + @('--project', $HostProject))).ok) { Die "Cannot enable the APIs in $HostProject." }
    Ok "APIs enabled in $HostProject"

    if (-not (G @('iam', 'service-accounts', 'describe', $SaEmail, '--project', $HostProject)).ok) {
        $null = G @('iam', 'service-accounts', 'create', $SaName, '--project', $HostProject, '--display-name', 'AtGlance Cloud Connect (read-only)')
        Start-Sleep -Seconds 5 # a new service account takes a moment to show in IAM
    }
    Ok "Service account $SaEmail"
    foreach ($role in $Roles) {
        if (-not (Bind 'add' "serviceAccount:$SaEmail" $role)) { Die "Cannot grant $role on $Scope." 3 }
        Ok "Granted $role on $Scope"
    }

    $KeyFile = ''
    if ($Jwks) {
        if (-not (G @('iam', 'workload-identity-pools', 'describe', $Pool, '--location=global', '--project', $HostProject)).ok) {
            $null = G @('iam', 'workload-identity-pools', 'create', $Pool, '--location=global', '--project', $HostProject, '--display-name', 'AtGlance')
        }
        $verb = if ((G @('iam', 'workload-identity-pools', 'providers', 'describe', $Provider, '--location=global', '--workload-identity-pool', $Pool, '--project', $HostProject)).ok) { 'update-oidc' } else { 'create-oidc' }
        $p = G @('iam', 'workload-identity-pools', 'providers', $verb, $Provider, '--location=global', '--workload-identity-pool', $Pool, '--project', $HostProject,
            '--issuer-uri', $Issuer, '--jwk-json-path', (Join-Path $Work 'jwks.json'), '--attribute-mapping', 'google.subject=assertion.sub',
            '--attribute-condition', "assertion.sub=='$Subject'")
        if (-not $p.ok) { Die "Cannot set up the identity pool provider: $($p.out)" }
        $null = G @('iam', 'service-accounts', 'add-iam-policy-binding', $SaEmail, '--project', $HostProject, '--role', 'roles/iam.workloadIdentityUser', '--member', $Principal)
        Ok "Workload identity: the console's key may act as $SaEmail"
    } elseif ($MetadataSa) {
        $null = G @('iam', 'service-accounts', 'add-iam-policy-binding', $SaEmail, '--project', $HostProject, '--role', 'roles/iam.serviceAccountTokenCreator', '--member', "serviceAccount:$MetadataSa")
        Ok "$MetadataSa may act as $SaEmail"
    } else {
        $KeyFile = Join-Path (Get-Location) 'atglance-reader-key.json'
        $k = G @('iam', 'service-accounts', 'keys', 'create', $KeyFile, '--iam-account', $SaEmail, '--project', $HostProject)
        if (-not $k.ok) { Die "Cannot create the key: $($k.out)" }
        Warn "Key file ${KeyFile}: upload it in the console, then delete it here. It does not expire."
    }

    $BillingTable = ''
    if ($BillingProject -and $BillingDataset) {
        if (-not (G @('projects', 'add-iam-policy-binding', $BillingProject, '--member', "serviceAccount:$SaEmail", '--role', 'roles/bigquery.jobUser', '--condition=None', '--quiet')).ok) {
            Die "Cannot grant roles/bigquery.jobUser on $BillingProject." 3
        }
        if (-not (G @('add-iam-policy-binding', "--member=serviceAccount:$SaEmail", '--role=roles/bigquery.dataViewer', "${BillingProject}:$BillingDataset") 'bq').ok) {
            Die "Cannot grant roles/bigquery.dataViewer on the dataset ${BillingProject}:$BillingDataset." 3
        }
        $tables = ((G @('ls', '--max_results', '1000', '--format=csv', "${BillingProject}:$BillingDataset") 'bq').out -split "`n") | ForEach-Object { ($_ -split ',')[0] }
        $found = ($tables | Where-Object { $_ -like 'gcp_billing_export_resource_v1_*' } | Select-Object -First 1)
        if (-not $found) { $found = ($tables | Where-Object { $_ -like 'gcp_billing_export_v1_*' } | Select-Object -First 1) }
        if ($found) { $BillingTable = "$BillingProject.$BillingDataset.$found"; Ok "Billing export $BillingTable" }
        else { Warn "No billing export table in ${BillingProject}:$BillingDataset yet. Turn it on in Billing > Billing export > BigQuery export (Detailed usage cost)." }
    }

    Write-Host ''
    Write-Host 'Done. Enter these values in the console (Cloud Connections > Add a connection > Google Cloud):'
    Write-Host "MODE=$Mode"
    Write-Host "SCOPE=$Scope"
    Write-Host "HOST_PROJECT=$HostProject"
    Write-Host "SA_EMAIL=$SaEmail"
    if ($Jwks) { Write-Host "WIF_AUDIENCE=$Audience" }
    if ($KeyFile) { Write-Host "KEY_FILE=$KeyFile" }
    if ($BillingTable) { Write-Host "BILLING_TABLE=$BillingTable" }
    exit 0
} finally {
    Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
}
