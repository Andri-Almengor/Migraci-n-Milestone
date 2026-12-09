# Responsibility: gate and journal one vendor-supported upgrade hop in a disposable lab.
# The interactive vendor wizard is the only upgrade execution mechanism. No fresh-install
# arguments, automatic database replacement, forced service changes or production execution.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($module in @('BackupPackage','Planning','Inventory','SqlBackup','UpgradeCompatibility','Workspace')) {
    Import-Module (Join-Path $PSScriptRoot "$module.psm1") -ErrorAction Stop
}

function Assert-UpgradeHop {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Catalog,[Parameter(Mandatory)][string]$Edition,
        [Parameter(Mandatory)][string]$From,[Parameter(Mandatory)][string]$To,
        [int]$WindowsServerYear,[int]$SqlServerYear,[int[]]$DotNetMajors = @())
    if ($From -eq $To) { throw 'An upgrade requires a distinct target release.' }
    $route = Find-DocumentedUpgradeRoute -Catalog $Catalog -Edition $Edition -Source $From -Target $To
    if ($route.status -ne 'documented-review-required' -or @($route.releases).Count -ne 2) {
        throw 'No explicit direct vendor-documented hop. Do not skip intermediate releases.'
    }
    foreach ($release in @($From,$To)) {
        $assessment = Get-UpgradeEnvironmentAssessment -Catalog $Catalog -Edition $Edition -Release $release -WindowsServerYear $WindowsServerYear -SqlServerYear $SqlServerYear -DotNetMajors $DotNetMajors
        if ($assessment.status -ne 'major-requirements-listed') { throw "Environment requirements not confirmed for $release." }
    }
    return $route
}

function Get-LabManagementRegisteredVersion {
    param($Inventory)
    $probe = @($Inventory.probes | Where-Object { $_.name -eq 'products' -and $_.status -eq 'ok' })
    if ($probe.Count -ne 1) { throw 'Product inventory unavailable.' }
    $product = @($probe[0].data | Where-Object DisplayName -match '(?i)XProtect.*Management Server')
    if ($product.Count -ne 1 -or -not $product[0].DisplayVersion) { throw 'Exactly one registered Management Server required.' }
    return [string]$product[0].DisplayVersion
}

function Invoke-LabUpgradeHop {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$RestoreFolder,
        [Parameter(Mandatory)][string]$ValidationReport,
        [Parameter(Mandatory)][string]$Installer,
        [Parameter(Mandatory)][ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$InstallerHash,
        [Parameter(Mandatory)][string]$Edition,
        [Parameter(Mandatory)][string]$From,
        [Parameter(Mandatory)][string]$To,
        [Parameter(Mandatory)][string]$ExpectedCurrentVersion,
        [Parameter(Mandatory)][string]$ExpectedTargetVersion,
        [Parameter(Mandatory)][int]$WindowsServerYear,
        [Parameter(Mandatory)][int]$SqlServerYear,
        [Parameter(Mandatory)][int[]]$DotNetMajors,
        [Parameter(Mandatory)][string]$SqlServer,
        [Parameter(Mandatory)][string]$Root
    )
    # The shipped catalog has no certified edges at present. Fail before any effects.
    $route = Assert-UpgradeHop -Catalog (Read-UpgradeCatalog) -Edition $Edition -From $From -To $To -WindowsServerYear $WindowsServerYear -SqlServerYear $SqlServerYear -DotNetMajors $DotNetMajors
    $restore = Assert-PackageLocalPath -Path $RestoreFolder
    $intent = Get-Content -LiteralPath (Assert-PackageLocalPath -Path (Join-Path $restore 'management-restore-intent.json')) -Raw -Encoding UTF8 | ConvertFrom-Json
    $result = Get-Content -LiteralPath (Assert-PackageLocalPath -Path (Join-Path $restore 'management-restore-result.json')) -Raw -Encoding UTF8 | ConvertFrom-Json
    $validationPath = Assert-PackageLocalPath -Path $ValidationReport
    $validation = Get-Content -LiteralPath $validationPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($intent.schemaVersion -ne 1 -or $result.schemaVersion -ne 1 -or $validation.schemaVersion -ne 1 -or
        $intent.host -ne $env:COMPUTERNAME -or $result.host -ne $env:COMPUTERNAME -or $validation.host -ne $env:COMPUTERNAME -or
        $env:COMPUTERNAME -in @($intent.originHost,$intent.destinationHost) -or $intent.originHost -eq $intent.destinationHost -or
        $intent.productionApproved -ne $false -or $result.productionApproved -ne $false -or $validation.productionApproved -ne $false -or
        $result.status -ne 'lab-configuration-sql-restored' -or $result.checkDb -ne 'passed' -or
        $validation.status -ne 'observed-configuration-matches-review-required' -or @($validation.issues).Count -ne 0 -or
        $result.manifestSha256 -ne $intent.manifestSha256 -or $validation.manifestSha256 -ne $result.manifestSha256 -or
        $result.sqlServer -ne $intent.sqlServer -or $result.registeredManagementVersion -ne $ExpectedCurrentVersion -or
        $ExpectedCurrentVersion -eq $ExpectedTargetVersion) { throw 'Matching same-version lab restore and topology evidence required.' }
    $inventory = Get-MigrationInventory -Role Destination
    if (-not $inventory.elevated -or 'ManagementServer' -notin $inventory.detectedRoles -or 'RecordingServer' -in $inventory.detectedRoles -or
        (Get-LabManagementRegisteredVersion $inventory) -cne $ExpectedCurrentVersion) { throw 'Unexpected current lab role or version.' }
    $selection = Get-SqlBackupSelection -Server $SqlServer
    if ($selection.serverName -ne $result.sqlServer -or @($selection.databases | Where-Object { $_.name -ceq 'Surveillance' -and $_.state -eq 'ONLINE' -and -not $_.isEncrypted }).Count -ne 1) {
        throw 'Expected local unencrypted lab configuration database required.'
    }
    $exe = Assert-PackageLocalPath -Path $Installer
    if ([IO.Path]::GetExtension($exe) -ne '.exe') { throw 'Official EXE required.' }
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Protected existing workspace required.' }
    $marker = Join-Path $restore 'lab-upgrade-consumed.json'
    if (Test-Path -LiteralPath $marker) { throw 'Restore already consumed; reconcile lab before any further hop.' }
    $guard = [IO.File]::Open($exe,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        $evidence = Get-InstallerEvidence -Path $exe
        if ($evidence.signatureStatus -ne 'Valid' -or $evidence.signer -notmatch '(?i)Milestone Systems' -or $evidence.sha256 -ne $InstallerHash) { throw 'Installer signature or trusted hash mismatch.' }
        if (-not $PSCmdlet.ShouldProcess($env:COMPUTERNAME,'Back up lab database and launch interactive vendor upgrade wizard')) { return }
        $folder = New-MigrationWorkspace -Root $rootPath
        Write-MigrationJson -Path (Join-Path $folder 'lab-upgrade-intent.json') -Data ([pscustomobject]@{
            schemaVersion = 1; host = $env:COMPUTERNAME; originHost = $intent.originHost; destinationHost = $intent.destinationHost
            fromRelease = $From; toRelease = $To; edition = $Edition; expectedCurrentVersion = $ExpectedCurrentVersion
            expectedTargetVersion = $ExpectedTargetVersion; installerSha256 = $InstallerHash; route = $route
            manifestSha256 = $result.manifestSha256; sqlServer = $selection.serverName; status = 'intent-recorded'; productionApproved = $false
        })
        Write-MigrationJson -Path $marker -Data ([pscustomobject]@{ runFolder = $folder; status = 'consumed'; productionApproved = $false })
        $checkpoint = Join-Path $folder 'pre-upgrade-lab.bak'
        $backup = Invoke-SqlCopyOnlyBackup -Server $SqlServer -ExpectedServerName $selection.serverName -Database 'Surveillance' -Path $checkpoint
        Write-MigrationJson -Path (Join-Path $folder 'lab-upgrade-checkpoint.json') -Data ([pscustomobject]@{
            backup = $backup; sha256 = (Get-FileHash -LiteralPath $checkpoint -Algorithm SHA256).Hash; productionApproved = $false
        })
        if ((Get-LabManagementRegisteredVersion (Get-MigrationInventory -Role Destination)) -cne $ExpectedCurrentVersion) { throw 'Installed version changed after checkpoint.' }
        # No undocumented flags. The operator selects Custom/Keep existing data
        # where offered by the exact version and completes license prompts manually.
        $process = Start-Process -FilePath $exe -WorkingDirectory $folder -Wait -PassThru
        try { $exit = $process.ExitCode } finally { $process.Dispose() }
        $report = [pscustomobject]@{
            schemaVersion = 1; host = $env:COMPUTERNAME; installerSha256 = $InstallerHash
            exitCode = $exit; expectedTargetVersion = $ExpectedTargetVersion
            status = if ($exit -eq 0) { 'wizard-returned-success-review-required' } else { 'reconciliation-required' }
            productionApproved = $false; functionalValidation = 'not-performed'
        }
        Write-MigrationJson -Path (Join-Path $folder 'lab-upgrade-result.json') -Data $report
        return [pscustomobject]@{ folder = $folder; report = $report }
    }
    finally { $guard.Dispose() }
}

function New-LabUpgradeObservation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RunFolder)
    $folder = Assert-PackageLocalPath -Path $RunFolder
    $path = Assert-PackageLocalPath -Path (Join-Path $folder 'lab-upgrade-intent.json')
    $intent = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($intent.schemaVersion -ne 1 -or $intent.host -ne $env:COMPUTERNAME -or $intent.productionApproved -ne $false -or
        $env:COMPUTERNAME -in @($intent.originHost,$intent.destinationHost)) { throw 'Wrong lab upgrade intent.' }
    $inventory = Get-MigrationInventory -Role Destination
    $version = Get-LabManagementRegisteredVersion $inventory
    $report = [pscustomobject]@{
        schemaVersion = 1; host = $env:COMPUTERNAME; intentSha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
        status = if ($version -ceq $intent.expectedTargetVersion) { 'expected-version-observed-review-required' } else { 'version-differs-reconciliation-required' }
        observedVersion = $version; expectedVersion = $intent.expectedTargetVersion
        inventory = $inventory; productionApproved = $false; functionalValidation = 'not-performed'
    }
    Write-MigrationJson -Path (Join-Path $folder ('lab-upgrade-observation-' + [guid]::NewGuid().ToString('N') + '.json')) -Data $report
    return $report
}
Export-ModuleMember -Function Assert-UpgradeHop, Invoke-LabUpgradeHop, New-LabUpgradeObservation
