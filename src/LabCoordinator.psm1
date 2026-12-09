# Responsibility: sequence real same-version management rehearsals on one isolated
# lab host. Journal intent before effects, bind module reports to the run and require
# operator review. Production approval and automatic retries do not exist.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($module in @('Workspace','BackupPackage','Planning','Integration','InstallerDiscovery','InstallerLab','ManagementRestoreLab','ManagementValidation')) {
    Import-Module (Join-Path $PSScriptRoot "$module.psm1") -ErrorAction Stop
}

function Get-LabCoordinatorDefinition {
    @(
        [pscustomobject]@{ id='prepare'; title='Verificar paquete y preparar expediente'; artifact='integration-dossier.json'; status='correlated-preparation-only' }
        [pscustomobject]@{ id='discover'; title='Obtener argumentos oficiales'; artifact='installer-discovery-result.json'; status='arguments-generated-review-required' }
        [pscustomobject]@{ id='install'; title='Instalar version original en laboratorio'; artifact='lab-install-result.json'; status='installer-returned-success-validation-required' }
        [pscustomobject]@{ id='restore'; title='Restaurar SQL en laboratorio'; artifact='management-restore-result.json'; status='lab-configuration-sql-restored' }
        [pscustomobject]@{ id='validate'; title='Comparar configuracion recuperada'; artifact='management-validation.json'; status='observed-configuration-matches-review-required' }
    )
}

function Get-LabJsonFile {
    param([string]$Path)
    $local = Assert-PackageLocalPath -Path $Path
    $file = Get-Item -LiteralPath $local -Force
    if ($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 32MB) { throw 'Invalid coordinator JSON file.' }
    $bytes = [IO.File]::ReadAllBytes($local)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    [pscustomobject]@{ path=$local; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}

function Invoke-LabCoordinatorLock {
    param([string]$Folder,[scriptblock]$CriticalSection)
    $local = Assert-PackageLocalPath -Path $Folder
    if (-not (Test-Path -LiteralPath $local -PathType Container)) { throw 'Coordinator directory not found.' }
    $lockPath = Assert-PackageLocalPath -Path (Join-Path $local 'lab-coordinator.lock')
    $lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { & $CriticalSection $local }
    finally { $lock.Dispose() }
}

function Get-LabStagePath {
    param([string]$Folder,[string]$Step,[string]$Kind)
    Join-Path $Folder ("stage-$Step-$Kind.json")
}

function Read-LabCoordinatorArtifact {
    param([string]$Folder,[string]$Path,$Definition)
    $artifact = Get-LabJsonFile $Path
    $prefix = $Folder.TrimEnd('\') + '\'
    if (-not $artifact.path.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -or
        [IO.Path]::GetFileName($artifact.path) -cne $Definition.artifact) { throw 'Artifact outside coordinator run or wrong name.' }
    return $artifact
}

function Read-LabCoordinatorState {
    param([string]$Folder)
    $config = Get-LabJsonFile (Join-Path $Folder 'lab-coordinator.json')
    $c = $config.data
    if ($c.schemaVersion -ne 1 -or $c.mode -ne 'IsolatedSameVersionLab' -or
        $c.productionApproved -ne $false -or $c.host -ne $env:COMPUTERNAME -or
        [string]::IsNullOrWhiteSpace($c.originHost) -or [string]::IsNullOrWhiteSpace($c.destinationHost) -or
        $c.originHost -eq $c.destinationHost -or $c.host -in @($c.originHost,$c.destinationHost)) { throw 'Invalid lab coordinator identity.' }
    $steps = @()
    $previousComplete = $true
    foreach ($definition in @(Get-LabCoordinatorDefinition)) {
        $id = $definition.id
        $intentPath = Get-LabStagePath $Folder $id 'intent'
        $resultPath = Get-LabStagePath $Folder $id 'result'
        $reviewPath = Get-LabStagePath $Folder $id 'review'
        $intent = $null; $result = $null; $review = $null; $artifact = $null
        if (Test-Path -LiteralPath $intentPath) { $intent = Get-LabJsonFile $intentPath }
        if (Test-Path -LiteralPath $resultPath) { $result = Get-LabJsonFile $resultPath }
        if (Test-Path -LiteralPath $reviewPath) { $review = Get-LabJsonFile $reviewPath }
        if (($result -and -not $intent) -or ($review -and -not $result) -or ($intent -and -not $previousComplete)) { throw 'Invalid journal dependency chain.' }
        $status = 'pending'
        if ($intent) {
            if ($intent.data.step -ne $id -or $intent.data.configSha256 -ne $config.sha256 -or $intent.data.productionApproved -ne $false) { throw 'Invalid stage intent.' }
            $status = 'recovery-required'
        }
        if ($result) {
            if ($result.data.step -ne $id -or $result.data.intentSha256 -ne $intent.sha256 -or $result.data.productionApproved -ne $false) { throw 'Invalid stage result.' }
            if ($result.data.status -eq 'module-returned') {
                $artifact = Read-LabCoordinatorArtifact -Folder $Folder -Path $result.data.artifactPath -Definition $definition
                if ($artifact.sha256 -ne $result.data.artifactSha256 -or $artifact.data.status -ne $definition.status -or $artifact.data.productionApproved -ne $false) {
                    throw 'Module evidence changed or is incomplete.'
                }
                $status = 'awaiting-review'
            }
            elseif ($result.data.status -ne 'failed') { throw 'Unknown stage result.' }
        }
        if ($review) {
            if ($status -ne 'awaiting-review' -or $review.data.step -ne $id -or
                $review.data.resultSha256 -ne $result.sha256 -or $review.data.productionApproved -ne $false -or
                $review.data.evidenceSha256 -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid operator review record.' }
            $status = 'reviewed'
        }
        $steps += [pscustomobject]@{ id=$id; title=$definition.title; status=$status
            artifactPath=if ($artifact) { $artifact.path } else { $null }
            artifactSha256=if ($artifact) { $artifact.sha256 } else { $null }
            resultSha256=if ($result) { $result.sha256 } else { $null } }
        $previousComplete = $status -eq 'reviewed'
    }
    $next = @($steps | Where-Object status -ne 'reviewed' | Select-Object -First 1)
    $status = if ($next.Count) { $next[0].status } else { 'same-version-rehearsal-reviewed' }
    $abandoned = Join-Path $Folder 'lab-coordinator-abandoned.json'
    if (Test-Path -LiteralPath $abandoned) {
        $record = Get-LabJsonFile $abandoned
        if ($record.data.configSha256 -ne $config.sha256 -or $record.data.productionApproved -ne $false -or
            $record.data.evidenceSha256 -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid abandonment record.' }
        $status = 'abandoned'
    }
    [pscustomobject]@{ config=$config; steps=$steps; status=$status
        nextStep=if ($next.Count -and $status -ne 'abandoned') { $next[0] } else { $null }
        productionApproved=$false }
}

function New-LabCoordinator {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$PackageFolder,
        [Parameter(Mandatory)][ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$ManifestHash,
        [Parameter(Mandatory)][string]$DestinationProfile,[Parameter(Mandatory)][string]$Installer,
        [Parameter(Mandatory)][ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$InstallerHash)
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Existing protected lab root required.' }
    $package = Assert-PackageLocalPath -Path $PackageFolder
    $manifest = Get-LabJsonFile (Join-Path $package 'manifest.json')
    if ($manifest.sha256 -ne $ManifestHash) { throw 'Trusted manifest hash mismatch.' }
    $null = Test-MigrationBackupPackage -Folder $package
    $origin = Get-LabJsonFile (Join-Path $package 'origin-profile.json')
    $destination = Get-LabJsonFile $DestinationProfile
    if ($origin.data.schemaVersion -ne 1 -or $destination.data.schemaVersion -ne 1 -or
        $origin.data.operatorRole -ne 'Origin' -or $destination.data.operatorRole -ne 'Destination' -or
        $manifest.data.originHost -ne $origin.data.computerName -or
        [string]::IsNullOrWhiteSpace($destination.data.computerName) -or
        $origin.data.computerName -eq $destination.data.computerName -or
        $env:COMPUTERNAME -in @($origin.data.computerName,$destination.data.computerName) -or
        'ManagementServer' -notin $origin.data.detectedRoles) { throw 'Separate lab host and valid original profiles required.' }
    $entry = @($manifest.data.artifacts | Where-Object name -eq 'origin-profile.json')
    if ($entry.Count -ne 1 -or $entry[0].sha256 -ne $origin.sha256 -or
        (Get-FileHash -LiteralPath $manifest.path -Algorithm SHA256).Hash -ne $manifest.sha256) { throw 'Original profile or manifest changed.' }
    if (@($manifest.data.sqlBackups | Where-Object database -CEQ 'Surveillance').Count -ne 1) { throw 'Original Surveillance backup required.' }
    $exe = Assert-PackageLocalPath -Path $Installer
    $evidence = Get-InstallerEvidence -Path $exe
    if ([IO.Path]::GetExtension($exe) -ne '.exe' -or $evidence.signatureStatus -ne 'Valid' -or
        $evidence.signer -notmatch '(?i)Milestone Systems' -or $evidence.sha256 -ne $InstallerHash) { throw 'Verified official EXE required.' }
    $folder = New-MigrationWorkspace -Root $rootPath
    Write-MigrationJson -Path (Join-Path $folder 'lab-coordinator.json') -Data ([pscustomobject]@{
        schemaVersion=1; mode='IsolatedSameVersionLab'; runId=[guid]::NewGuid().ToString('N')
        host=$env:COMPUTERNAME; originHost=$origin.data.computerName; destinationHost=$destination.data.computerName
        packageFolder=$package; manifestSha256=$ManifestHash; destinationProfile=$destination.path
        destinationSha256=$destination.sha256; installer=$exe; installerSha256=$InstallerHash
        createdAtUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
    })
    return $folder
}

function Get-LabCoordinatorStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        [pscustomobject]@{ folder=$local; status=$state.status; steps=$state.steps; nextStep=$state.nextStep
            mode='IsolatedSameVersionLab'; productionApproved=$false }
    }
}

function Assert-LabCoordinatorInputs {
    param($Config)
    foreach ($pair in @(
        @{path=(Join-Path $Config.packageFolder 'manifest.json'); hash=$Config.manifestSha256},
        @{path=$Config.destinationProfile; hash=$Config.destinationSha256},
        @{path=$Config.installer; hash=$Config.installerSha256}
    )) {
        if ((Get-FileHash -LiteralPath (Assert-PackageLocalPath -Path $pair.path) -Algorithm SHA256).Hash -ne $pair.hash) { throw 'Pinned input changed.' }
    }
}

function Invoke-LabCoordinatorStep {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param([Parameter(Mandatory)][string]$Folder,
        [Parameter(Mandatory)][ValidateSet('prepare','discover','install','restore','validate')][string]$Step,
        [string]$ReviewedArguments,[string]$ArgumentsHash,[string]$License,[string]$SqlServer,
        [string]$ExpectedSqlName,[string]$AfterProfile,[string]$PreflightReport,[string]$PreflightHash,[string]$BindingEvidence,[string]$BindingEvidenceHash)
    # Preserve caller's confirmation decision; module adapters retain their own guards.
    if (-not $PSCmdlet.ShouldProcess($Folder,"Run laboratory step $Step")) { return }
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        if ($state.status -ne 'pending' -or $state.nextStep.id -ne $Step) { throw 'Only the next pending stage may execute. Reconcile before repeating.' }
        $config = $state.config.data
        Assert-LabCoordinatorInputs $config
        if ($Step -eq 'install' -and (-not $ReviewedArguments -or $ArgumentsHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or -not $License)) { throw 'Reviewed XML, its trusted hash and lab license required.' }
        if ($Step -eq 'restore' -and (-not $SqlServer -or -not $ExpectedSqlName -or -not $PreflightReport -or -not $BindingEvidence -or $PreflightHash -notmatch '\A[A-Fa-f0-9]{64}\z' -or $BindingEvidenceHash -notmatch '\A[A-Fa-f0-9]{64}\z')) { throw 'Local SQL endpoint, reviewed preflight and independent binding attestation required.' }
        if ($Step -eq 'validate' -and -not $AfterProfile) { throw 'Post-restore advanced lab profile required.' }
        $definition = @(Get-LabCoordinatorDefinition | Where-Object id -eq $Step)[0]
        $intentPath = Get-LabStagePath $local $Step 'intent'
        $resultPath = Get-LabStagePath $local $Step 'result'
        Write-MigrationJson -Path $intentPath -Data ([pscustomobject]@{
            step=$Step; configSha256=$state.config.sha256; atUtc=[DateTime]::UtcNow.ToString('o')
            productionApproved=$false
        })
        $intentHash = (Get-FileHash -LiteralPath $intentPath -Algorithm SHA256).Hash
        try {
            switch ($Step) {
                'prepare' {
                    $result = New-IntegratedPreparation -PackageFolder $config.packageFolder -ExpectedManifestHash $config.manifestSha256 -DestinationProfile $config.destinationProfile -SourceInstaller $config.installer -Operation Migrate -Root $local
                    $artifactPath = $result.dossierPath
                }
                'discover' {
                    $result = Invoke-LabInstallerDiscovery -Installer $config.installer -ExpectedSha256 $config.installerSha256 -OriginHost $config.originHost -DestinationHost $config.destinationHost -Root $local -Confirm:$false
                    $artifactPath = Join-Path $result.folder $definition.artifact
                }
                'install' {
                    $discovery = @($state.steps | Where-Object id -eq 'discover')[0].artifactPath
                    $result = Invoke-LabFreshInstallation -DiscoveryFolder (Split-Path -Parent $discovery) -Installer $config.installer -ExpectedInstallerHash $config.installerSha256 -ReviewedArguments $ReviewedArguments -ExpectedArgumentsHash $ArgumentsHash -License $License -OriginHost $config.originHost -DestinationHost $config.destinationHost -Root $local -ExpectedRole ManagementServer -Confirm:$false
                    $artifactPath = Join-Path $result.folder $definition.artifact
                }
                'restore' {
                    $installation = @($state.steps | Where-Object id -eq 'install')[0].artifactPath
                    $result = Invoke-ManagementRestoreLab -PackageFolder $config.packageFolder -ExpectedManifestHash $config.manifestSha256 -DestinationProfile $config.destinationProfile -InstallRunFolder (Split-Path -Parent $installation) -SqlServer $SqlServer -ExpectedSqlName $ExpectedSqlName -Root $local -PreflightReport $PreflightReport -PreflightHash $PreflightHash -BindingEvidence $BindingEvidence -BindingEvidenceHash $BindingEvidenceHash -Confirm:$false
                    $artifactPath = Join-Path $result.folder $definition.artifact
                }
                'validate' {
                    $null = Test-MigrationBackupPackage -Folder $config.packageFolder
                    $manifest = Get-LabJsonFile (Join-Path $config.packageFolder 'manifest.json')
                    $origin = Get-LabJsonFile (Join-Path $config.packageFolder 'origin-profile.json')
                    $entry = @($manifest.data.artifacts | Where-Object name -eq 'origin-profile.json')
                    if ($manifest.sha256 -ne $config.manifestSha256 -or $entry.Count -ne 1 -or $entry[0].sha256 -ne $origin.sha256) { throw 'Origin evidence changed.' }
                    $after = Read-MigrationProfile -Path (Assert-PackageLocalPath -Path $AfterProfile) -Role Destination
                    if ($after.computerName -ne $config.host) { throw 'Expected lab inventory.' }
                    $restored = @($state.steps | Where-Object id -eq 'restore')[0].artifactPath
                    $restore = Get-LabJsonFile $restored
                    $report = New-ManagementValidationReport -Origin $origin.data -After $after -RestoreReport $restore.data -ExpectedManifestHash $config.manifestSha256
                    $output = New-MigrationWorkspace -Root $local
                    $artifactPath = Join-Path $output $definition.artifact
                    Write-MigrationJson -Path $artifactPath -Data $report
                }
            }
            $artifact = Read-LabCoordinatorArtifact -Folder $local -Path $artifactPath -Definition $definition
            if ($artifact.data.status -ne $definition.status -or $artifact.data.productionApproved -ne $false) { throw 'Module did not return the expected evidence status.' }
            Write-MigrationJson -Path $resultPath -Data ([pscustomobject]@{
                step=$Step; intentSha256=$intentHash; status='module-returned'; artifactPath=$artifact.path
                artifactSha256=$artifact.sha256; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
            })
        }
        catch {
            if (-not (Test-Path -LiteralPath $resultPath)) {
                Write-MigrationJson -Path $resultPath -Data ([pscustomobject]@{
                    step=$Step; intentSha256=$intentHash; status='failed'; errorType=$_.Exception.GetType().FullName
                    atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
                })
            }
            Write-Warning "Coordinator requires reconciliation at $local. Do not repeat the operation."
            throw
        }
        return (Read-LabCoordinatorState $local).status
    }
}

function Test-LabCoordinatorRestorePreflight {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$SqlServer,[Parameter(Mandatory)][string]$ExpectedSqlName)
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        if ($state.status -ne 'pending' -or $state.nextStep.id -ne 'restore') { throw 'Restore is not the next pending laboratory stage.' }
        $config = $state.config.data
        Assert-LabCoordinatorInputs $config
        $installation = @($state.steps | Where-Object id -eq 'install')[0].artifactPath
        $report = Invoke-ManagementRestoreLab -PackageFolder $config.packageFolder -ExpectedManifestHash $config.manifestSha256 -DestinationProfile $config.destinationProfile -InstallRunFolder (Split-Path -Parent $installation) -SqlServer $SqlServer -ExpectedSqlName $ExpectedSqlName -Root $local -WhatIf
        if ($null -eq $report -or $report.status -ne 'restore-preflight-checks-passed-review-required' -or $report.restorePerformed -ne $false -or $report.productionApproved -ne $false) { throw 'Expected non-mutating preflight result.' }
        $output = New-MigrationWorkspace -Root $local
        $path = Join-Path $output 'management-restore-preflight.json'
        Write-MigrationJson -Path $path -Data $report
        [pscustomobject]@{ path=$path; report=$report; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
    }
}

function Get-LabFunctionalBasis {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        if ($state.status -ne 'same-version-rehearsal-reviewed') { throw 'Finish and review all same-version rehearsal stages before functional assessment.' }
        $config = $state.config.data
        Assert-LabCoordinatorInputs $config
        $null = Test-MigrationBackupPackage -Folder $config.packageFolder
        $manifest = Get-LabJsonFile (Join-Path $config.packageFolder 'manifest.json')
        $origin = Get-LabJsonFile (Join-Path $config.packageFolder 'origin-profile.json')
        $entry = @($manifest.data.artifacts | Where-Object name -eq 'origin-profile.json')
        if ($manifest.sha256 -ne $config.manifestSha256 -or $entry.Count -ne 1 -or $entry[0].sha256 -ne $origin.sha256) { throw 'Original evidence changed.' }
        $step = @($state.steps | Where-Object id -eq 'validate')[0]
        $report = Get-LabJsonFile $step.artifactPath
        if ($report.sha256 -ne $step.artifactSha256 -or $report.data.manifestSha256 -ne $manifest.sha256 -or
            $report.data.host -ne $config.host -or $report.data.status -ne 'observed-configuration-matches-review-required' -or
            @($report.data.issues).Count -ne 0) { throw 'Matching reviewed management report required.' }
        Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1') -ErrorAction Stop
        $topology = Get-RoleSwapTopology -Profile $origin.data
        if (@(Get-TopologyStateIssues -Topology $topology -Label 'baseline').Count -gt 0 -or
            $topology.recorders.Count -lt 1 -or $topology.cameras.Count -lt 1) { throw 'Nonempty known-state topology required for this functional test kit.' }
        foreach ($kind in @('recorders','hardware','cameras')) {
            if ($report.data.baselineCounts.$kind -ne $topology.$kind.Count -or
                $report.data.observedCounts.$kind -ne $topology.$kind.Count) { throw 'Topology counts differ from reviewed report.' }
        }
        [pscustomobject]@{
            configSha256=$state.config.sha256; validationSha256=$report.sha256; manifestSha256=$manifest.sha256
            host=$config.host; siteId=$topology.siteId
            recorders=@($topology.recorders.Keys | Sort-Object)
            hardware=@($topology.hardware.Values | Sort-Object id | Select-Object id,recorderId,enabled)
            cameras=@($topology.cameras.Values | Sort-Object id | Select-Object id,hardwareId,recorderId,enabled,recordingEnabled)
            productionApproved=$false
        }
    }
}

function Register-LabCoordinatorReview {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$Step,
        [Parameter(Mandatory)][ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$ExpectedResultHash,
        [Parameter(Mandatory)][string]$EvidenceFile)
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        if ($state.status -ne 'awaiting-review' -or $state.nextStep.id -ne $Step -or
            $state.nextStep.resultSha256 -ne $ExpectedResultHash) { throw 'Review is stale or not the next stage.' }
        $file = Get-Item -LiteralPath (Assert-PackageLocalPath -Path $EvidenceFile)
        if ($file.PSIsContainer -or $file.Length -lt 1) { throw 'Nonempty manual review evidence required.' }
        Write-MigrationJson -Path (Get-LabStagePath $local $Step 'review') -Data ([pscustomobject]@{
            step=$Step; resultSha256=$ExpectedResultHash; evidenceSha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
            attestation='operator-reviewed-not-certified'; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
        })
    }
}

function Stop-LabCoordinatorRun {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][string]$EvidenceFile,[string]$ExpectedStep,[string]$ExpectedStatus)
    Invoke-LabCoordinatorLock $Folder {
        param($local)
        $state = Read-LabCoordinatorState $local
        if ($state.status -notin @('recovery-required','awaiting-review','pending')) { throw 'Run cannot be abandoned in its current state.' }
        if (($ExpectedStatus -and $state.status -ne $ExpectedStatus) -or
            ($ExpectedStep -and ($null -eq $state.nextStep -or $state.nextStep.id -ne $ExpectedStep))) { throw 'Coordinator changed; reload before abandoning.' }
        $file = Get-Item -LiteralPath (Assert-PackageLocalPath -Path $EvidenceFile)
        if ($file.PSIsContainer -or $file.Length -lt 1) { throw 'Nonempty recovery evidence required.' }
        Write-MigrationJson -Path (Join-Path $local 'lab-coordinator-abandoned.json') -Data ([pscustomobject]@{
            configSha256=$state.config.sha256; evidenceSha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
            status='abandoned'; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
        })
    }
}
Export-ModuleMember -Function New-LabCoordinator, Get-LabCoordinatorStatus, Invoke-LabCoordinatorStep, Register-LabCoordinatorReview, Stop-LabCoordinatorRun, Test-LabCoordinatorRestorePreflight, Get-LabFunctionalBasis
