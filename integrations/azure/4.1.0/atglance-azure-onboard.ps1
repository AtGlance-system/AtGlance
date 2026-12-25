<#
.SYNOPSIS
    AtGlance Azure Cloud Connect: onboarding (premium feature cloud_connect_azure, console 4.0.0+).

.DESCRIPTION
    Gives the AtGlance Management Console read-only access to an Azure tenant. Run it in Azure
    Cloud Shell (PowerShell) or in PowerShell 7+ with the Az module, signed in with
    Connect-AzAccount to the tenant.

    Only built-in read-only roles are assigned: Reader and Cost Management Reader, and Security
    Reader with -SecurityScanning. Nothing in this script grants write access. Running it again changes nothing already in place.

    Exit codes: 0 done, 1 usage or Azure error, 2 not signed in, 3 missing permission to assign
    roles at the chosen scope.

.PARAMETER TenantId
    Tenant to onboard (default: the signed-in tenant).
.PARAMETER Name
    App registration name (default: atglance-cloud-connect).
.PARAMETER CertYears
    Certificate validity in years, 1 or 2 (default: 1).
.PARAMETER PerSubscription
    Assign the roles on every enabled subscription of the tenant instead of at the Tenant Root
    Management Group (subscriptions created later then need a re-run).
.PARAMETER Subscriptions
    With -PerSubscription: only these subscription IDs.
.PARAMETER ManagedIdentity
    Object (principal) ID of the console's managed identity; no app or certificate is created.
.PARAMETER RotateCert
    Add a new certificate to the existing app; the old one keeps working until you remove it.
.PARAMETER Revoke
    Remove the AtGlance role assignments made by this script.
.PARAMETER DeleteApp
    With -Revoke: also delete the app registration and its certificates.
.PARAMETER SecurityScanning
    Also assign Security Reader (read-only), for the console's security scanner (opt-in;
    -Revoke always removes it).
.PARAMETER OutDir
    Folder for the new certificate file (default: your home folder).

.EXAMPLE
    ./atglance-azure-onboard.ps1
.EXAMPLE
    ./atglance-azure-onboard.ps1 -PerSubscription -Subscriptions 00000000-0000-0000-0000-000000000001
.EXAMPLE
    ./atglance-azure-onboard.ps1 -ManagedIdentity 11111111-2222-3333-4444-555555555555
.EXAMPLE
    ./atglance-azure-onboard.ps1 -Revoke -DeleteApp
#>
[CmdletBinding()]
param(
    [string] $TenantId,
    [string] $Name = 'atglance-cloud-connect',
    [ValidateRange(1, 2)] [int] $CertYears = 1,
    [switch] $PerSubscription,
    [string[]] $Subscriptions,
    [string] $ManagedIdentity,
    [switch] $RotateCert,
    [switch] $Revoke,
    [switch] $DeleteApp,
    [switch] $SecurityScanning,
    [string] $OutDir = $HOME
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Built-in role definition IDs (the same in every tenant).
$Roles = [ordered]@{
    'Reader'                 = 'acdd72a7-3385-48ef-bd42-f606fba81ae7'
    'Cost Management Reader' = '72fafb9e-0641-4937-9268-a91bfd8191a3'
}
# Security Reader: assigned when asked for, and always removed by -Revoke.
if ($SecurityScanning -or $Revoke) { $Roles['Security Reader'] = '39bc4728-0917-49c7-9d2c-d95423bc2eb4' }
$GuidPattern = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'

function Say([string] $m)  { Write-Host "  $m" }
function Ok([string] $m)   { Write-Host '  ok  ' -ForegroundColor Green -NoNewline; Write-Host $m }
function Warn([string] $m) { Write-Host '  !   ' -ForegroundColor Yellow -NoNewline; Write-Host $m }
function Fail([string] $m, [int] $code = 1) {
    Write-Host '  x   ' -ForegroundColor Red -NoNewline; Write-Host $m
    # Stopped after a new certificate was made: say where it is, or it is lost (a second run
    # reuses the app and makes no new one).
    $cert = (Get-Variable -Name newCert -Scope Script -ErrorAction SilentlyContinue).Value
    if ($cert) { Warn "The new certificate (with its private key) is $($cert.Path). Keep it for the console: a second run does not print it again." }
    exit $code
}

if ($PSVersionTable.PSVersion.Major -lt 7) { Fail 'PowerShell 7 or later is needed (Azure Cloud Shell has it).' }
if ($ManagedIdentity -and $ManagedIdentity -notmatch $GuidPattern) { Fail '-ManagedIdentity needs the identity''s object (principal) ID, a GUID.' }
if ($Subscriptions -and -not $PerSubscription) { Fail '-Subscriptions needs -PerSubscription.' }
if ($DeleteApp -and -not $Revoke) { Fail '-DeleteApp needs -Revoke.' }
if ($ManagedIdentity -and $RotateCert) { Fail '-RotateCert is for the service principal, not a managed identity.' }
foreach ($m in 'Az.Accounts', 'Az.Resources') {
    if (-not (Get-Module -ListAvailable -Name $m)) { Fail "Module $m not found. Run: Install-Module Az -Scope CurrentUser" }
}

$ctx = Get-AzContext
if (-not $ctx) { Fail 'Not signed in. Run: Connect-AzAccount' 2 }
if (-not $TenantId) { $TenantId = $ctx.Tenant.Id }
if ($TenantId -notmatch $GuidPattern) { Fail '-TenantId must be the tenant ID (a GUID).' }
if ($TenantId -ne $ctx.Tenant.Id) { Fail "You are signed in to tenant $($ctx.Tenant.Id), not $TenantId. Run: Connect-AzAccount -Tenant $TenantId" 2 }

$RootScope = "/providers/Microsoft.Management/managementGroups/$TenantId"

$RootHelp = "You cannot assign roles at the Tenant Root Management Group.`n" +
    "      You need Owner or User Access Administrator there. A Global Administrator can get it:`n" +
    "      Microsoft Entra ID > Properties > Access management for Azure resources > Yes, then sign in again.`n" +
    "      Or run with -PerSubscription to assign the roles on each subscription instead."

# Whether the signed-in user may create role assignments at $scope, checked before anything is
# created. $false: may not (no such permission, or no access at all). $true: may, or it could not
# be checked (the role assignment itself then decides).
function Test-CanAssign([string] $scope) {
    try {
        $r = Invoke-AzRestMethod -Method GET -Path "$scope/providers/Microsoft.Authorization/permissions?api-version=2022-04-01" -ErrorAction Stop
    } catch { return $true }
    if ($r.StatusCode -eq 403) { return $false }
    if ($r.StatusCode -ne 200) { return $true }
    $grants = '*', 'microsoft.authorization/*', 'microsoft.authorization/roleassignments/*', 'microsoft.authorization/roleassignments/write'
    $denies = 'microsoft.authorization/*', 'microsoft.authorization/*/write', 'microsoft.authorization/roleassignments/*', 'microsoft.authorization/roleassignments/write'
    foreach ($p in @(($r.Content | ConvertFrom-Json).value)) {
        $actions = @(@($p.actions) | ForEach-Object { "$_".ToLowerInvariant() })
        $raw = if ($p.PSObject.Properties['notActions']) { @($p.notActions) } else { @() }
        $notActions = @($raw | ForEach-Object { "$_".ToLowerInvariant() })
        if (($actions | Where-Object { $_ -in $grants }) -and -not ($notActions | Where-Object { $_ -in $denies })) { return $true }
    }
    return $false
}

function Get-Scopes {
    if (-not $PerSubscription) { return @($RootScope) }
    if ($Subscriptions) { return @($Subscriptions | ForEach-Object { "/subscriptions/$($_.Trim())" }) }
    return @(Get-AzSubscription -TenantId $TenantId | Where-Object State -eq 'Enabled' | ForEach-Object { "/subscriptions/$($_.Id)" })
}

function Get-Direct([string] $principal, [string] $roleId, [string] $scope) {
    @(Get-AzRoleAssignment -ObjectId $principal -Scope $scope -ErrorAction SilentlyContinue |
        Where-Object { $_.RoleDefinitionId -eq $roleId -and $_.Scope -eq $scope })
}

function Add-Roles([string] $principal, [string] $scope) {
    foreach ($role in $Roles.GetEnumerator()) {
        if ((Get-Direct $principal $role.Value $scope).Count -gt 0) { Ok "$($role.Key) on $scope (already assigned)"; continue }
        for ($try = 1; $try -le 6; $try++) {
            try {
                New-AzRoleAssignment -ObjectId $principal -ObjectType ServicePrincipal -RoleDefinitionId $role.Value -Scope $scope | Out-Null
                Ok "$($role.Key) on $scope"
                break
            } catch {
                $msg = $_.Exception.Message
                if ($msg -match 'PrincipalNotFound|does not exist in the directory') {
                    if ($try -eq 6) { Fail "The principal $principal is still not visible to Azure RBAC. Wait a minute and run the script again." }
                    Start-Sleep -Seconds 10
                } elseif ($msg -match 'AuthorizationFailed|does not have authorization|Forbidden') {
                    if ($scope -eq $RootScope) {
                        Fail $RootHelp 3
                    }
                    Fail "You cannot assign roles on $scope (Owner or User Access Administrator needed there)." 3
                } else {
                    Fail "Role assignment failed for $($role.Key) on ${scope}: $msg"
                }
            }
        }
    }
}

function Remove-Roles([string] $principal, [string] $scope) {
    foreach ($role in $Roles.GetEnumerator()) {
        $found = Get-Direct $principal $role.Value $scope
        if ($found.Count -eq 0) { Say "$($role.Key) on ${scope}: not assigned"; continue }
        $found | ForEach-Object { $_ | Remove-AzRoleAssignment | Out-Null }
        Ok "Removed $($role.Key) on $scope"
    }
}

# Self-signed RSA 2048 certificate; returns the public certificate and the PEM file path
# (certificate + PKCS#8 private key, the format the console accepts).
function New-AtglanceCertificate {
    $rsa = [System.Security.Cryptography.RSA]::Create(2048)
    try {
        $req = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
            "CN=$Name", $rsa, [System.Security.Cryptography.HashAlgorithmName]::SHA256,
            [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $notBefore = [DateTimeOffset]::UtcNow.AddMinutes(-5)
        $cert = $req.CreateSelfSigned($notBefore, $notBefore.AddYears($CertYears))
        $stamp = (Get-Date).ToUniversalTime().ToString('yyyyMMdd-HHmmss')
        $path = Join-Path $OutDir "$Name-$stamp.pem"
        # PemEncoding.Write returns char[]: make each a string before joining.
        $certPem = [string]::new([System.Security.Cryptography.PemEncoding]::Write('CERTIFICATE', $cert.RawData))
        $keyPem = [string]::new([System.Security.Cryptography.PemEncoding]::Write('PRIVATE KEY', $rsa.ExportPkcs8PrivateKey()))
        [System.IO.File]::WriteAllText($path, "$certPem`n$keyPem`n")
        if (-not $IsWindows) { chmod 600 $path }
        return @{ Cert = $cert; Path = $path }
    } finally {
        $rsa.Dispose()
    }
}

function Add-Certificate([string] $appObjectId) {
    $c = New-AtglanceCertificate
    New-AzADAppCredential -ObjectId $appObjectId -CertValue ([Convert]::ToBase64String($c.Cert.RawData)) `
        -StartDate $c.Cert.NotBefore.ToUniversalTime() -EndDate $c.Cert.NotAfter.ToUniversalTime() | Out-Null
    return $c
}

Write-Host ''
Write-Host 'AtGlance Azure Cloud Connect onboarding'
Say "Tenant: $TenantId"

# ---- Managed identity: role assignments only ---------------------------------------------------
if ($ManagedIdentity) {
    Say "Managed identity (object ID): $ManagedIdentity"
    $scopes = Get-Scopes
    if ($scopes.Count -eq 0) { Fail "No enabled subscriptions found in tenant $TenantId." }
    foreach ($s in $scopes) { if ($Revoke) { Remove-Roles $ManagedIdentity $s } else { Add-Roles $ManagedIdentity $s } }
    if (-not $Revoke) {
        Write-Host ''
        Say 'Done. In the console: Cloud Connections > Connect Azure,'
        Say "choose Managed identity, tenant ID $TenantId, and the identity's client ID if it is user-assigned."
    }
    exit 0
}

# ---- Service principal with a certificate ------------------------------------------------------
$app = @(Get-AzADApplication -DisplayName $Name -ErrorAction SilentlyContinue) | Select-Object -First 1

if ($Revoke) {
    if (-not $app) { Fail "No app registration named $Name in this tenant; nothing to revoke." }
    $sp = Get-AzADServicePrincipal -ApplicationId $app.AppId -ErrorAction SilentlyContinue
    if ($sp) { foreach ($s in Get-Scopes) { Remove-Roles $sp.Id $s } }
    if ($DeleteApp) {
        Remove-AzADApplication -ObjectId $app.Id
        Ok "Deleted app registration $Name ($($app.AppId)) with its service principal and certificates"
    }
    Write-Host ''
    Say 'Access revoked. Disconnect the tenant in the console too (Cloud Connections).'
    exit 0
}

$newCert = $null
# Check the role permission first: never leave an app registration and a certificate behind when
# the roles cannot be assigned.
if (-not $PerSubscription -and -not (Test-CanAssign $RootScope)) { Fail $RootHelp 3 }
if (-not $app) {
    $app = New-AzADApplication -DisplayName $Name -SignInAudience AzureADMyOrg
    $newCert = Add-Certificate $app.Id
    Ok "Created app registration $Name ($($app.AppId)) with a certificate"
} else {
    Ok "App registration $Name exists ($($app.AppId))"
    $creds = @(Get-AzADAppCredential -ObjectId $app.Id)
    # Password credentials have no Type property (StrictMode): test for it first.
    $isCert = { $_.PSObject.Properties['Type'] -and $_.Type -eq 'AsymmetricX509Cert' }
    $certs = @($creds | Where-Object $isCert)
    $secrets = @($creds | Where-Object { -not (& $isCert) })
    if ($secrets.Count -gt 0) { Warn "The app has $($secrets.Count) client secret(s). AtGlance does not use secrets; remove them in Entra ID > App registrations > $Name." }
    if ($RotateCert -or $certs.Count -eq 0) {
        $newCert = Add-Certificate $app.Id
        Ok 'Added a new certificate (existing certificates still work until you remove them)'
    } else {
        Ok "A certificate is already registered ($($certs.Count)). No .pem file for the console? Run again with -RotateCert."
    }
}

$sp = Get-AzADServicePrincipal -ApplicationId $app.AppId -ErrorAction SilentlyContinue
if (-not $sp) { $sp = New-AzADServicePrincipal -ApplicationId $app.AppId; Ok 'Created its service principal' }

$scopes = Get-Scopes
if ($scopes.Count -eq 0) { Fail "No enabled subscriptions found in tenant $TenantId." }
foreach ($s in $scopes) { Add-Roles $sp.Id $s }

Write-Host ''
Write-Host 'Enter these in the console: Cloud Connections > Connect Azure'
Say "Tenant ID:   $TenantId"
Say "Client ID:   $($app.AppId)"
if ($newCert) {
    Say "Certificate: $($newCert.Path) (expires $($newCert.Cert.NotAfter.ToUniversalTime().ToString('yyyy-MM-dd')) UTC)"
    Write-Host ''
    Warn 'The certificate file holds the private key. Upload it to the console, then delete it here:'
    Warn "  Remove-Item '$($newCert.Path)'"
    Warn 'In Cloud Shell: download it first (Manage files > Download), and keep no other copy.'
} else {
    Say 'Certificate: unchanged (the console keeps using the one it has)'
}
if ($PerSubscription) { Warn 'Per-subscription roles: subscriptions created later need this script run again.' }
