# Responsibility: execute a fresh vendor installation in a dedicated disposable lab.
# Bind the installer, generated template and manually reviewed XML to immutable hashes.
# Record intent before starting; never retry automatically or claim functional success.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1')
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'Inventory.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')
Import-Module (Join-Path $PSScriptRoot 'InstallerConfiguration.psm1')

function Assert-LabInstallFile {
    param([string]$Path,[string]$Extension)
    $local = Assert-PackageLocalPath -Path $Path
    $file = Get-Item -LiteralPath $local -Force
    if ($file.PSIsContainer -or $file.Extension -ne $Extension -or $file.Length -le 0) {
        throw 'Expected regular nonempty local installation file.'
    }
    return $local
}

function Assert-InstallerLabHost {
    param([string]$OriginHost,[string]$DestinationHost)
    if ([string]::IsNullOrWhiteSpace($OriginHost) -or [string]::IsNullOrWhiteSpace($DestinationHost) -or
        $OriginHost -eq $DestinationHost -or $env:COMPUTERNAME -in @($OriginHost,$DestinationHost)) {
        throw 'Separate isolated laboratory host required.'
    }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Run as an authorized administrator.'
    }
    $inventory = Get-MigrationInventory -Role Destination
    foreach ($name in @('products','services')) {
        $probe = @($inventory.probes | Where-Object { $_.name -eq $name -and $_.status -eq 'ok' })
        if ($probe.Count -ne 1) { throw 'Unable to confirm clean laboratory host.' }
        if ($name -eq 'products' -and @($probe[0].data).Count -gt 0) { throw 'Existing Milestone products found.' }
        if ($name -eq 'services' -and @($probe[0].data | Where-Object {
            $_.Name -match 'Milestone|XProtect|VideoOS' -or $_.DisplayName -match 'Milestone|XProtect|VideoOS'
        }).Count -gt 0) { throw 'Existing XProtect services found.' }
    }
}

function Invoke-LabFreshInstallation {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$DiscoveryFolder,
        [Parameter(Mandatory)][string]$Installer,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedInstallerHash,
        [Parameter(Mandatory)][string]$ReviewedArguments,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedArgumentsHash,
        [Parameter(Mandatory)][string]$License,
        [Parameter(Mandatory)][string]$OriginHost,
        [Parameter(Mandatory)][string]$DestinationHost,
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][ValidateSet('ManagementServer','RecordingServer')][string]$ExpectedRole
    )
    Assert-InstallerLabHost -OriginHost $OriginHost -DestinationHost $DestinationHost
    $discovery = Assert-PackageLocalPath -Path $DiscoveryFolder
    $discoveryResult = Assert-LabInstallFile -Path (Join-Path $discovery 'installer-discovery-result.json') -Extension '.json'
    $record = Get-Content -LiteralPath $discoveryResult -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($record.schemaVersion -ne 1 -or $record.status -ne 'arguments-generated-review-required' -or
        $record.productionApproved -ne $false -or $record.host -ne $env:COMPUTERNAME -or
        $record.originHost -ne $OriginHost -or $record.destinationHost -ne $DestinationHost -or
        $record.installerSha256 -ne $ExpectedInstallerHash) { throw 'Discovery evidence does not match this host and installer.' }
    $template = Assert-LabInstallFile -Path (Join-Path $discovery 'generated/Arguments.xml') -Extension '.xml'
    $exe = Assert-LabInstallFile -Path $Installer -Extension '.exe'
    $xml = Assert-LabInstallFile -Path $ReviewedArguments -Extension '.xml'
    $lic = Assert-LabInstallFile -Path $License -Extension '.lic'
    if ($template -eq $xml) { throw 'Keep generated template unchanged; select a reviewed copy.' }
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Existing protected lab workspace required.' }
    $marker = Join-Path $discovery 'lab-install-consumed.json'
    if (Test-Path -LiteralPath $marker) { throw 'Discovery already used; reconcile and reset lab before repeating.' }
    $guards = New-Object 'System.Collections.Generic.List[System.IDisposable]'
    try {
        foreach ($path in @($template,$exe,$xml,$lic)) {
            $guards.Add([IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
        }
        $evidence = Get-InstallerEvidence -Path $exe
        if ($evidence.signatureStatus -ne 'Valid' -or $evidence.signer -notmatch '(?i)Milestone Systems' -or
            $evidence.sha256 -ne $ExpectedInstallerHash -or
            (Get-FileHash -LiteralPath $template -Algorithm SHA256).Hash -ne $record.argumentsSha256 -or
            (Get-FileHash -LiteralPath $xml -Algorithm SHA256).Hash -ne $ExpectedArgumentsHash) {
            throw 'Signature, installer or XML hash mismatch.'
        }
        $comparison = Compare-InstallerArgumentFiles -Template $template -Reviewed $xml
        $arguments = New-LabInstallationArguments -ArgumentsPath $xml -LicensePath $lic
        if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Fresh XProtect installation in disposable lab')) { return }
        $folder = New-MigrationWorkspace -Root $rootPath
        $intent = [pscustomobject]@{
            schemaVersion = 1; host = $env:COMPUTERNAME; originHost = $OriginHost; destinationHost = $DestinationHost; expectedRole = $ExpectedRole
            installerSha256 = $evidence.sha256; reviewedArgumentsSha256 = $ExpectedArgumentsHash
            templateSha256 = $record.argumentsSha256; changedKeys = $comparison.changedKeys
            atUtc = [DateTime]::UtcNow.ToString('o'); status = 'intent-recorded'; productionApproved = $false
        }
        Write-MigrationJson -Path (Join-Path $folder 'lab-install-intent.json') -Data $intent
        # Write once in discovery folder: concurrent or repeated use must fail.
        Write-MigrationJson -Path $marker -Data ([pscustomobject]@{ runFolder = $folder; status = 'consumed'; productionApproved = $false })
        try {
            $process = Start-Process -FilePath $exe -ArgumentList $arguments -WorkingDirectory $folder -Wait -PassThru
            try { $exit = $process.ExitCode }
            finally { $process.Dispose() }
            $status = if ($exit -eq 0) { 'installer-returned-success-validation-required' }
                elseif ($exit -in @(3010,1641)) { 'reboot-reconciliation-required' } else { 'recovery-required' }
            $report = [pscustomobject]@{
                schemaVersion = 1; host = $env:COMPUTERNAME; originHost = $OriginHost; destinationHost = $DestinationHost; expectedRole = $ExpectedRole
                installerSha256 = $evidence.sha256; reviewedArgumentsSha256 = $ExpectedArgumentsHash
                exitCode = $exit; status = $status; functionalValidation = 'not-performed'; productionApproved = $false
            }
            Write-MigrationJson -Path (Join-Path $folder 'lab-install-result.json') -Data $report
            return [pscustomobject]@{ folder = $folder; report = $report }
        }
        catch {
            Write-Warning "Installation intent retained at $folder. Reconcile lab state before any retry."
            throw
        }
    }
    finally { foreach ($guard in $guards) { $guard.Dispose() } }
}

function New-LabInstallationObservation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunFolder)
    $folder = Assert-PackageLocalPath -Path $RunFolder
    $intentPath = Assert-LabInstallFile -Path (Join-Path $folder 'lab-install-intent.json') -Extension '.json'
    $intent = Get-Content -LiteralPath $intentPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($intent.schemaVersion -ne 1 -or $intent.productionApproved -ne $false -or
        $intent.status -ne 'intent-recorded' -or $intent.host -ne $env:COMPUTERNAME -or
        $intent.expectedRole -notin @('ManagementServer','RecordingServer')) { throw 'Invalid lab installation intent.' }
    $inventory = Get-MigrationInventory -Role Destination
    $report = [pscustomobject]@{
        schemaVersion = 1; host = $env:COMPUTERNAME; atUtc = [DateTime]::UtcNow.ToString('o')
        intentSha256 = (Get-FileHash -LiteralPath $intentPath -Algorithm SHA256).Hash
        status = if ($intent.expectedRole -in $inventory.detectedRoles) { 'expected-role-observed-review-required' } else { 'expected-role-not-observed' }
        expectedRole = $intent.expectedRole; inventory = $inventory
        functionalValidation = 'not-performed'; productionApproved = $false
    }
    $path = Join-Path $folder ('lab-install-observation-' + [guid]::NewGuid().ToString('N') + '.json')
    Write-MigrationJson -Path $path -Data $report
    [pscustomobject]@{ path = $path; status = $report.status }
}
Export-ModuleMember -Function Invoke-LabFreshInstallation, New-LabInstallationObservation
