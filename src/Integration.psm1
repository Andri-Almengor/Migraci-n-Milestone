# Responsibility: correlate actual module outputs into one preparation dossier.
# Hashes bind files to this run, not to a trusted author. Never authorize production.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1')
Import-Module (Join-Path $PSScriptRoot 'DestinationPreparation.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')

function Read-IntegrationEvidence {
    param([string]$Path)
    $local = Assert-PackageLocalPath -Path $Path
    $item = Get-Item -LiteralPath $local -Force
    if ($item.PSIsContainer -or $item.Length -le 0 -or $item.Length -gt 32MB) { throw 'Invalid evidence file.' }
    # Read and hash the same bytes, rather than hashing a second read of the file.
    $bytes = [IO.File]::ReadAllBytes($local)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    $json = [Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
    [pscustomobject]@{ path = $local; sha256 = $hash; data = ($json | ConvertFrom-Json) }
}

function Test-LabReportBinding {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Report,[Parameter(Mandatory)]$Manifest,[Parameter(Mandatory)][string]$ManifestHash)
    if ($Report.schemaVersion -ne 1 -or $Report.status -ne 'laboratory-sql-checks-passed' -or
        $Report.productionApproved -ne $false -or $Report.manifestSha256 -ne $ManifestHash -or
        $Report.laboratoryServer -eq $Manifest.sqlServer -or
        [string]::IsNullOrWhiteSpace($Report.laboratoryServer)) {
        throw 'Lab report does not match this backup package.'
    }
    $expected = @($Manifest.sqlBackups)
    $actual = @($Report.databases)
    if ($expected.Count -eq 0 -or $expected.Count -ne $actual.Count) { throw 'Lab report database coverage differs.' }
    $seen = @{}
    foreach ($entry in $actual) {
        if ($entry.laboratoryDatabase -notmatch '\ADMS_LAB_[a-fA-F0-9]{32}_[0-9]{4}\z' -or
            $seen.ContainsKey([string]$entry.originalDatabase) -or
            $entry.checkDb -ne 'passed' -or $entry.status -ne 'restored-restricted' -or
            @($expected | Where-Object database -CEQ $entry.originalDatabase).Count -ne 1) {
            throw 'Invalid or incomplete laboratory restore evidence.'
        }
        $seen[[string]$entry.originalDatabase] = $true
    }
    return $true
}

function New-IntegratedPreparation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PackageFolder,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedManifestHash,
        [Parameter(Mandatory)][string]$DestinationProfile,
        [Parameter(Mandatory)][string]$SourceInstaller,
        [string]$TargetInstaller,
        [string]$LabReport,
        [Parameter(Mandatory)][ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation,
        [Parameter(Mandatory)][string]$Root
    )
    $package = Assert-PackageLocalPath -Path $PackageFolder
    $manifest = Read-IntegrationEvidence (Join-Path $package 'manifest.json')
    if ($manifest.sha256 -ne $ExpectedManifestHash) { throw 'Manifest differs from trusted origin hash.' }
    $verified = Test-MigrationBackupPackage -Folder $package
    $originFile = Read-IntegrationEvidence (Join-Path $package 'origin-profile.json')
    $entry = @($manifest.data.artifacts | Where-Object name -eq 'origin-profile.json')
    if ($entry.Count -ne 1 -or $entry[0].sha256 -ne $originFile.sha256 -or
        (Get-FileHash -LiteralPath $manifest.path -Algorithm SHA256).Hash -ne $manifest.sha256) { throw 'Package changed during review.' }
    $destinationFile = Read-IntegrationEvidence $DestinationProfile
    $origin = $originFile.data
    $destination = $destinationFile.data
    $source = Get-InstallerEvidence -Path (Assert-PackageLocalPath -Path $SourceInstaller)
    $target = $null
    if ($Operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
        if (-not $TargetInstaller) { throw 'Target installer required.' }
        $target = Get-InstallerEvidence -Path (Assert-PackageLocalPath -Path $TargetInstaller)
    }
    $plan = New-MigrationPlan -Origin $origin -Destination $destination -Operation $Operation -SourceInstaller $source -TargetInstaller $target
    $preparation = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $source -PackageVerification $verified
    $lab = $null
    $labStatus = 'not-provided'
    if ($LabReport) {
        $lab = Read-IntegrationEvidence $LabReport
        $null = Test-LabReportBinding -Report $lab.data -Manifest $manifest.data -ManifestHash $manifest.sha256
        $labStatus = 'report-matches-package-not-independently-certified'
    }
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Protected existing workspace required.' }
    $folder = New-MigrationWorkspace -Root $rootPath
    $planPath = Join-Path $folder 'migration-plan.json'
    $prepPath = Join-Path $folder 'destination-preparation.json'
    Write-MigrationJson -Path $planPath -Data $plan
    Write-MigrationJson -Path $prepPath -Data $preparation
    $dossier = [pscustomobject]@{
        schemaVersion = 1; createdAtUtc = [DateTime]::UtcNow.ToString('o')
        status = 'correlated-preparation-only'; executionAllowed = $false; productionApproved = $false
        operation = $Operation; originHost = $origin.computerName; destinationHost = $destination.computerName
        evidence = [pscustomobject]@{
            manifestSha256 = $manifest.sha256; originProfileSha256 = $originFile.sha256
            destinationProfileSha256 = $destinationFile.sha256; sourceInstallerSha256 = $source.sha256
            targetInstallerSha256 = if ($target) { $target.sha256 } else { $null }
            labReportSha256 = if ($lab) { $lab.sha256 } else { $null }
            planSha256 = (Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash
            preparationSha256 = (Get-FileHash -LiteralPath $prepPath -Algorithm SHA256).Hash
        }
        checks = [pscustomobject]@{
            backupPackage = $verified.status; labReport = $labStatus
            installerSignature = $source.signatureStatus; provenance = 'operator-supplied-trusted-channel'
            xprotectFunctionalTest = 'not-performed'; productionExecution = 'blocked'
        }
        blockers = @($plan.blockers) + @($preparation.blockers)
    }
    $dossierPath = Join-Path $folder 'integration-dossier.json'
    Write-MigrationJson -Path $dossierPath -Data $dossier
    [pscustomobject]@{ folder = $folder; planPath = $planPath; dossierPath = $dossierPath; dossier = $dossier }
}
Export-ModuleMember -Function Test-LabReportBinding, New-IntegratedPreparation
