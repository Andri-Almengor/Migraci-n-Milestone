# Dependency-free unit checks. No real XProtect server, SQL connection or installer is required.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'src/Planning.psm1')
Import-Module (Join-Path $root 'src/Workspace.psm1')

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Throws {
    param([scriptblock]$Action, [string]$Message)
    $threw = $false
    try { & $Action | Out-Null } catch { $threw = $true }
    Assert-True $threw $Message
}

Write-Host 'START: foundation assertions'
$origin = [pscustomobject]@{ schemaVersion = 1; computerName = 'LAB-A'; operatorRole = 'Origin'; detectedRoles = @('ManagementServer'); status = 'collected'; probes = @() }
$destination = [pscustomobject]@{ schemaVersion = 1; computerName = 'LAB-B'; operatorRole = 'Destination'; detectedRoles = @('RecordingServer'); status = 'collected'; probes = @() }
$installer = [pscustomobject]@{ signatureStatus = 'Valid'; sha256 = 'fixture'; compatibility = 'unverified' }

$plan = New-MigrationPlan -Origin $origin -Destination $destination -Operation SwapAndUpgrade -SourceInstaller $installer -TargetInstaller $installer
Assert-True (-not $plan.executionAllowed) 'Planning must never allow execution.'
Assert-True ($plan.status -eq 'blocked-planning-only') 'Plan must be blocked.'
Assert-True (@($plan.stages | Where-Object description -match 'Upgrade').Count -gt 0) 'Upgrade stage missing.'
Assert-True (@($plan.stages | Where-Object description -match 'Retire destination').Count -eq 1) 'Recording preservation gate missing.'
Assert-Throws { New-MigrationPlan -Origin $origin -Destination $destination -Operation MigrateAndUpgrade -SourceInstaller $installer } 'Upgrade requires target installer.'

$destination.computerName = 'lab-a'
Assert-Throws { New-MigrationPlan -Origin $origin -Destination $destination -Operation Migrate -SourceInstaller $installer } 'Same host must be rejected.'
$destination.computerName = 'LAB-B'
$destination.status = 'partial'
$partial = New-MigrationPlan -Origin $origin -Destination $destination -Operation Migrate -SourceInstaller $installer
Assert-True ($partial.blockers -contains 'One or both inventories are partial.') 'Partial inventory blocker missing.'
Assert-True (@($partial.stages | Where-Object description -match '^Upgrade').Count -eq 0) 'Unexpected upgrade stage.'

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
try {
    $a = New-MigrationWorkspace -Root $temp
    $b = New-MigrationWorkspace -Root $temp
    Assert-True ($a -ne $b) 'Run directories must be unique.'
    $path = Join-Path $a 'inventory-origin.json'
    Write-MigrationJson -Path $path -Data $origin
    $profile = Read-MigrationProfile -Path $path -Role Origin
    Assert-True ($profile.computerName -eq 'LAB-A') 'JSON round trip failed.'
    Assert-Throws { Write-MigrationJson -Path $path -Data $destination } 'Existing reports must not be overwritten.'
    Assert-Throws { Read-MigrationProfile -Path $path -Role Destination } 'Wrong role must be rejected.'
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'All foundation assertions passed.'

# Phase 02: test boundaries without touching SQL, network, or real credentials.
Write-Host 'START: phase 02'
Import-Module (Join-Path $root 'src/SqlInventory.psm1')
Import-Module (Join-Path $root 'src/XProtectInventory.psm1')
Import-Module (Join-Path $root 'src/AdvancedInventory.psm1')
$connectionString = New-SqlInventoryConnectionString -Server 'LAB\SQL'
$builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$builder.set_ConnectionString($connectionString)
Assert-True ($builder['Integrated Security'] -and $builder['Encrypt'] -and -not $builder['TrustServerCertificate']) 'SQL secure defaults missing.'
Assert-True ($builder['Data Source'] -eq 'LAB\SQL') 'Incorrect SQL endpoint.'
$base = Get-XProtectApiBase -Gateway 'https://lab.example:443/'
Assert-True ($base -eq 'https://lab.example/api/rest/v1') 'Wrong API base.'
Assert-Throws { Get-XProtectApiBase -Gateway 'http://lab.example' } 'HTTP must be rejected.'
Assert-Throws { Get-XProtectApiBase -Gateway 'https://user:pass@lab.example' } 'URI credentials must be rejected.'
Assert-Throws { Get-XProtectApiBase -Gateway 'https://lab.example/?token=example' } 'URI query must be rejected.'
$fixture = [pscustomobject]@{ id = 'sample-id'; name = 'LAB camera'; enabled = $true; password = 'never-export'; address = 'https://user:password@lab.example'; nested = @{ secret = 'never-export' } }
$item = ConvertTo-XProtectInventoryItem -Item $fixture -Kind camera
Assert-True ($item.enabled -and $item.name -eq 'LAB camera') 'Metadata projection failed.'
Assert-True (-not $item.PSObject.Properties['password'] -and -not $item.PSObject.Properties['address'] -and -not $item.PSObject.Properties['nested']) 'Sensitive or unexpected fields leaked.'
$advancedProfile = Add-AdvancedMigrationInventory -Profile $origin
Assert-True ($advancedProfile.status -eq 'partial') 'Missing advanced evidence must remain partial.'
Assert-True (@($advancedProfile.advancedProbes | Where-Object status -eq 'not-requested').Count -eq 2) 'Skipped probe status incorrect.'
Write-Host 'All advanced inventory assertions passed.'

# Phase 03: verify package invariants without a live SQL instance or real backups.
Write-Host 'START: phase 03'
Import-Module (Join-Path $root 'src/SqlBackup.psm1')
Import-Module (Join-Path $root 'src/BackupPackage.psm1')
$header = [pscustomobject]@{
    DatabaseName = 'LAB'; BackupType = 1; Position = 1; IsCopyOnly = $true
    HasBackupChecksums = $true; IsDamaged = $false
}
Assert-BackupHeader -Header @($header) -Database 'LAB'
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'OTHER' } 'Unexpected database must be rejected.'
$header.IsCopyOnly = $false
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'LAB' } 'Non-copy-only backup must be rejected.'
$header.IsCopyOnly = $true
$header.HasBackupChecksums = $false
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'LAB' } 'Missing backup checksum must be rejected.'

$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $temp
    Write-MigrationJson -Path (Join-Path $temp 'origin-profile.json') -Data $origin
    [IO.File]::WriteAllText((Join-Path $temp 'configuration.cnf'), 'synthetic-config')
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'synthetic-backup')
    $artifacts = @(
        Get-PackageArtifact -Folder $temp -Name 'origin-profile.json' -Kind 'origin-profile'
        Get-PackageArtifact -Folder $temp -Name 'configuration.cnf' -Kind 'milestone-manual-configuration'
        Get-PackageArtifact -Folder $temp -Name 'database-0001.bak' -Kind 'sql-full-copy-only'
    )
    $manifest = [pscustomobject]@{
        schemaVersion = 1; status = 'artifacts-created'; restoreApproved = $false
        originHost = $origin.computerName; sqlServer = 'LABSQL'
        artifacts = $artifacts
        sqlBackups = @([pscustomobject]@{ database = 'LAB'; serverName = 'LABSQL'; fileName = 'database-0001.bak'; verification = 'sql-verifyonly-checksum-passed'; copyOnly = $true })
    }
    Write-MigrationJson -Path (Join-Path $temp 'manifest.json') -Data $manifest
    $verified = Test-MigrationBackupPackage -Folder $temp
    Assert-True ($verified.status -eq 'hashes-verified' -and -not $verified.restoreApproved) 'Valid fixture must not approve restore.'
    $copyRoot=Join-Path ([IO.Path]::GetTempPath()) ('DMS-copy-'+[guid]::NewGuid().ToString('N'))
    try {
        $null=New-Item -ItemType Directory -Path $copyRoot
        $copyRunner=Join-Path $root 'Start-AssistedMigration.ps1'
        $manifestHash=(Get-FileHash -LiteralPath (Join-Path $temp 'manifest.json') -Algorithm SHA256).Hash
        $copy=& $copyRunner -Mode CopyPackage -PackageFolder $temp -OutputRoot $copyRoot -ManifestHash $manifestHash -Confirmation 'COPIAR PAQUETE VERIFICADO'
        Assert-True ($copy.status -eq 'copy-hashes-verified' -and -not $copy.restoreApproved -and (Test-Path -LiteralPath (Join-Path $temp 'manifest.json'))) 'Package copy preserves source and does not approve restore.'
        $received=& $copyRunner -Mode VerifyReceivedPackage -PackageFolder $copy.folder -OutputRoot $copyRoot -ManifestHash $manifestHash -Confirmation 'VERIFICAR PAQUETE RECIBIDO'
        Assert-True ($received.status -eq 'received-hashes-verified' -and (Test-Path -LiteralPath $received.path) -and -not $received.restoreApproved) 'Receipt verifies independent hash and preserves report.'
        Assert-Throws { & $copyRunner -Mode VerifyReceivedPackage -PackageFolder $copy.folder -OutputRoot $copyRoot -ManifestHash ('0'*64) -Confirmation 'VERIFICAR PAQUETE RECIBIDO' } 'Wrong independently retained hash rejected.'
        [IO.File]::AppendAllText((Join-Path $copy.folder 'database-0001.bak'),'changed')
        Assert-Throws { & $copyRunner -Mode VerifyReceivedPackage -PackageFolder $copy.folder -OutputRoot $copyRoot -ManifestHash $manifestHash -Confirmation 'VERIFICAR PAQUETE RECIBIDO' } 'Changed copied artifact rejected.'
    } finally { if (Test-Path -LiteralPath $copyRoot) { Remove-Item -LiteralPath $copyRoot -Recurse -Force } }
    Assert-Throws { Get-PackageArtifact -Folder $temp -Name '../secret' -Kind 'test' } 'Traversal must be rejected.'
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'tampered-backup')
    Assert-Throws { Test-MigrationBackupPackage -Folder $temp } 'Tampered artifact must fail.'
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'synthetic-backup')
    [IO.File]::WriteAllText((Join-Path $temp 'extra.txt'), 'unexpected')
    Assert-Throws { Test-MigrationBackupPackage -Folder $temp } 'Unexpected file must fail.'
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'All backup package assertions passed.'

# Phase 04: pure destination comparisons and generated file mappings.
Write-Host 'START: phase 04'
Import-Module (Join-Path $root 'src/DestinationPreparation.psm1')
Import-Module (Join-Path $root 'src/SqlRestoreLab.psm1')
$origin.probes = @([pscustomobject]@{ name = 'products'; status = 'ok'; data = @([pscustomobject]@{ DisplayName = 'XProtect Management Server'; DisplayVersion = '24.2.0' }) })
$destination.probes = @([pscustomobject]@{ name = 'products'; status = 'ok'; data = @([pscustomobject]@{ DisplayName = 'XProtect Recording Server'; DisplayVersion = '24.2.0' }) })
$verification = [pscustomobject]@{ status = 'hashes-verified'; originHost = $origin.computerName }
$prep = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verification
Assert-True (-not $prep.executionAllowed) 'Destination preparation must not authorize execution.'
Assert-True (@($prep.productComparison | Where-Object comparison -eq 'destination-only-preserve-until-reviewed').Count -eq 1) 'Existing recorder must be preserved.'
$verification.originHost = 'OTHER'
Assert-Throws { New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verification } 'Wrong package origin must be rejected.'
$files = @(
    [pscustomobject]@{ LogicalName = 'data'; Type = 'D'; Size = 1024; IsPresent = $true },
    [pscustomobject]@{ LogicalName = 'log'; Type = 'L'; Size = 512; IsPresent = $true }
)
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$mapping = @(New-LabFileMapping -Files $files -Folder $temp)
Assert-True ($mapping.Count -eq 2 -and $mapping[0].targetPath.EndsWith('.mdf') -and $mapping[1].targetPath.EndsWith('.ldf')) 'Expected unique data/log paths.'
$files[1].Type = 'S'
Assert-Throws { New-LabFileMapping -Files $files -Folder $temp } 'Unsupported storage type must fail.'
$files[1].Type = 'L'
$files[1].LogicalName = 'data'
Assert-Throws { New-LabFileMapping -Files $files -Folder $temp } 'Duplicate logical names must fail.'
Write-Host 'All destination and laboratory restore planning assertions passed.'

# Phase 05: persistence, dependency gates, stale writers and interrupted simulation.
Write-Host 'START: phase 05'
Import-Module (Join-Path $root 'src/WorkflowDefinition.psm1')
Import-Module (Join-Path $root 'src/WorkflowState.psm1')
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $temp
    $planPath = Join-Path $temp 'migration-plan.json'
    Write-MigrationJson -Path $planPath -Data $plan
    Write-Host '05: create simulation'
    $created = New-MigrationWorkflow -Root $temp -PlanPath $planPath -Mode Simulation
    $folder = $created.folder
    $state = Get-MigrationWorkflow -Folder $folder
    Assert-True ($state.revision -eq 0 -and $state.mode -eq 'Simulation') 'Initial workflow state incorrect.'
    Assert-Throws { Update-MigrationWorkflow -Folder $folder -ExpectedRevision 0 -StepId 'backup' -Action Begin } 'Dependency bypass must fail.'
    Write-Host '05: begin first transition'
    $state = Update-MigrationWorkflow -Folder $folder -ExpectedRevision 0 -StepId inventory -Action Begin
    Assert-True ($state.steps[0].status -eq 'running' -and $state.revision -eq 1) 'Simulation begin failed.'
    Assert-True ($state.event.action -is [string] -and $state.event.action -ceq 'Begin') 'Transition must persist an action string, never a scriptblock.'
    $persisted = Get-Content -LiteralPath (Join-Path $folder 'revision-00000001.json') -Raw | ConvertFrom-Json
    Assert-True ($persisted.event.action -is [string] -and $persisted.event.action -ceq 'Begin') 'Persisted action must round-trip as a string.'
    Assert-Throws { Update-MigrationWorkflow -Folder $folder -ExpectedRevision 0 -StepId inventory -Action Approve } 'Stale revision must fail.'
    $reopened = Get-MigrationWorkflow -Folder $folder
    $summary = Get-MigrationWorkflowSummary -State $reopened
    Assert-True ($summary.status -eq 'reconciliation-required-on-resume') 'Interrupted simulation must remain visible.'
    $state = Update-MigrationWorkflow -Folder $folder -ExpectedRevision 1 -StepId inventory -Action RecoverInterrupted
    Assert-True ($state.steps[0].status -eq 'recovery-required') 'Recovery state missing.'
    Assert-Throws { Update-MigrationWorkflow -Folder $folder -ExpectedRevision 2 -StepId inventory -Action Begin } 'Blind retry must fail.'
    $state = Update-MigrationWorkflow -Folder $folder -ExpectedRevision 2 -StepId inventory -Action Reconcile
    Assert-True ($state.steps[0].status -eq 'pending') 'Reconciliation must reset to pending.'
    foreach ($step in @(Get-MigrationWorkflowDefinition -Operation $plan.operation)) {
        Write-Host "05: simulate $($step.id)"
        $state = Update-MigrationWorkflow -Folder $folder -ExpectedRevision $state.revision -StepId $step.id -Action Begin
        $state = Update-MigrationWorkflow -Folder $folder -ExpectedRevision $state.revision -StepId $step.id -Action Approve
    }
    $summary = Get-MigrationWorkflowSummary -State (Get-MigrationWorkflow -Folder $folder)
    Assert-True ($summary.status -eq 'simulation-complete' -and -not $summary.productionApproved) 'Simulation cannot approve production.'
    Assert-True ($state.steps[0].attempts -eq 2) 'Attempt count must persist.'

    Write-Host '05: create preparation'
    $prepRun = New-MigrationWorkflow -Root $temp -PlanPath $planPath -Mode Preparation
    $prepFolder = $prepRun.folder
    $state = $prepRun.state
    $hash = ('A' * 64)
    foreach ($step in @(Get-MigrationWorkflowDefinition -Operation $plan.operation | Where-Object kind -eq 'review')) {
        $state = Update-MigrationWorkflow -Folder $prepFolder -ExpectedRevision $state.revision -StepId $step.id -Action Begin
        Assert-True (@($state.steps | Where-Object { $_.id -eq $step.id -and $_.status -eq 'awaiting-manual' }).Count -eq 1) 'Manual checkpoint missing.'
        Assert-Throws { Update-MigrationWorkflow -Folder $prepFolder -ExpectedRevision $state.revision -StepId $step.id -Action Approve } 'Manual review requires evidence.'
        $state = Update-MigrationWorkflow -Folder $prepFolder -ExpectedRevision $state.revision -StepId $step.id -Action Approve -EvidenceSha256 $hash
    }
    $summary = Get-MigrationWorkflowSummary -State $state
    Assert-True ($summary.status -eq 'blocked' -and -not $summary.productionApproved) 'Preparation must block production.'
    Assert-Throws { Update-MigrationWorkflow -Folder $prepFolder -ExpectedRevision $state.revision -StepId 'install-original' -Action Begin } 'Production step must be blocked.'

    Write-Host '05: verify exclusive lock and hash chain'
    $lock = [IO.File]::Open((Join-Path $prepFolder 'workflow.lock'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Assert-Throws { Get-MigrationWorkflow -Folder $prepFolder } 'Concurrent workflow lock must fail.' }
    finally { $lock.Dispose() }
    $first = Join-Path $prepFolder 'revision-00000000.json'
    [IO.File]::AppendAllText($first, ' ')
    Assert-Throws { Get-MigrationWorkflow -Folder $prepFolder } 'Modified prior revision must fail chain validation.'
    Assert-True (@(Get-MigrationWorkflowDefinition -Operation Migrate | Where-Object id -in @('upgrade','retire-destination-recorder')).Count -eq 0) 'Unselected stages must be absent.'
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'All workflow state assertions passed.'

# Phase 06: real requirement catalogue and synthetic route graph.
Write-Host 'START: phase 06'
Import-Module (Join-Path $root 'src/UpgradeCompatibility.psm1')
$catalog = Read-UpgradeCatalog
$route = Find-DocumentedUpgradeRoute -Catalog $catalog -Edition 'Professional+' -Source '2024 R2' -Target '2026 R2'
Assert-True ($route.status -eq 'route-unverified' -and $route.releases.Count -eq 0) 'Unverified upgrade path must not be invented.'
$unknown = Find-DocumentedUpgradeRoute -Catalog $catalog -Edition Corporate -Source '2024 R2' -Target '2026 R2'
Assert-True ($unknown.status -eq 'requirements-unknown') 'Do not extrapolate edition requirements.'
Assert-Throws { Find-DocumentedUpgradeRoute -Catalog $catalog -Edition 'Professional+' -Source '2026 R2' -Target '2024 R2' } 'Downgrade must be rejected.'
$oldHost = Get-UpgradeEnvironmentAssessment -Catalog $catalog -Edition 'Professional+' -Release '2026 R2' -WindowsServerYear 2016 -SqlServerYear 2016 -DotNetMajors @(8)
Assert-True ($oldHost.status -eq 'requirements-not-met') 'Incompatible environment must block.'
$modernHost = Get-UpgradeEnvironmentAssessment -Catalog $catalog -Edition 'Professional+' -Release '2026 R2' -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10)
Assert-True ($modernHost.status -eq 'major-requirements-listed') 'Listed requirements not recognized.'
$assessment = New-UpgradeAssessment -Catalog $catalog -Edition 'Professional+' -Source '2024 R2' -Target '2026 R2' -Installers @() -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10)
Assert-True (-not $assessment.executionAllowed -and $assessment.requiredInstallerReleases.Count -eq 2) 'Assessment must remain blocked and require original and target installers.'
Assert-True (@($assessment.warnings | Where-Object { $_ -match 'Log Server' }).Count -eq 1) 'Log history migration warning missing.'
Assert-True (@($assessment.installerChecks | Where-Object status -eq 'missing-or-duplicate').Count -eq 2) 'Missing installer must be detected.'
# Test path resolution with synthetic edges only. These are not real compatibility claims.
$fixtureCatalog = [pscustomobject]@{
    releases = $catalog.releases
    routes = @(
        [pscustomobject]@{ edition = 'Professional+'; from = '2024 R2'; to = '2025 R2'; status = 'vendor-documented'; source = 'https://doc.milestonesys.com/test-fixture'; conditions = 'Synthetic only' }
        [pscustomobject]@{ edition = 'Professional+'; from = '2025 R2'; to = '2026 R2'; status = 'vendor-documented'; source = 'https://doc.milestonesys.com/test-fixture'; conditions = 'Synthetic only' }
    )
}
$fixtureRoute = Find-DocumentedUpgradeRoute -Catalog $fixtureCatalog -Edition 'Professional+' -Source '2024 R2' -Target '2026 R2'
Assert-True ($fixtureRoute.status -eq 'documented-review-required' -and $fixtureRoute.releases.Count -eq 3 -and $fixtureRoute.releases[1] -eq '2025 R2') 'Explicit intermediate path not found.'
$fixtureAssessment = New-UpgradeAssessment -Catalog $fixtureCatalog -Edition 'Professional+' -Source '2024 R2' -Target '2026 R2' -Installers @() -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10)
Assert-True ($fixtureAssessment.requiredInstallerReleases.Count -eq 3 -and -not $fixtureAssessment.executionAllowed) 'Intermediate installer required without execution approval.'
Write-Host 'All upgrade compatibility assertions passed.'

# Phase 07: synthetic topology, GUID preservation, unrelated device checks.
Write-Host 'START: phase 07'
Import-Module (Join-Path $root 'src/RoleSwap.psm1')
$site = '10000000-0000-0000-0000-000000000001'
$oldRecorder = '20000000-0000-0000-0000-000000000001'
$newRecorder = '20000000-0000-0000-0000-000000000002'
$otherRecorder = '20000000-0000-0000-0000-000000000003'
$hw = '30000000-0000-0000-0000-000000000001'
$cam = '40000000-0000-0000-0000-000000000001'
$unit = [pscustomobject]@{
    hardware = [pscustomobject]@{ id = $hw; name = 'Fixture hardware'; enabled = $true }
    cameras = @([pscustomobject]@{ id = $cam; name = 'Fixture camera'; enabled = $true; recordingEnabled = $true })
    cameraCount = 1
}
function New-FixtureRecorder {
    param([string]$Id,[object[]]$Units = @())
    [pscustomobject]@{
        recorder = [pscustomobject]@{ id = $Id; name = 'Fixture recorder' }
        hardware = $Units; hardwareCount = $Units.Count; storage = @()
    }
}
function New-FixtureRoleProfile {
    param([string]$HostName,[string]$Role,[object[]]$Recorders)
    [pscustomobject]@{
        computerName = $HostName; operatorRole = $Role
        detectedRoles = if ($Role -eq 'Origin') { @('ManagementServer') } else { @('RecordingServer') }
        advancedProbes = @([pscustomobject]@{
            name = 'xprotectConfiguration'; status = 'observed'
            data = [pscustomobject]@{
                status = 'observed'; sites = @([pscustomobject]@{ id = $site })
                recorders = $Recorders; recorderCount = $Recorders.Count
            }
        })
    }
}
$beforeRole = New-FixtureRoleProfile -HostName 'FIX-A' -Role Origin -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unit)),(New-FixtureRecorder -Id $otherRecorder))
$destinationRole = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @()
$afterRole = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder),(New-FixtureRecorder -Id $newRecorder -Units @($unit)),(New-FixtureRecorder -Id $otherRecorder))
$swap = New-RoleSwapAssessment -Origin $beforeRole -Destination $destinationRole -OldRecorderId $oldRecorder -NewRecorderId $newRecorder -AfterProfile $afterRole -HistoryStrategy KeepOldRecorder
Assert-True ($swap.topologyComparison -eq 'observed-mappings-match' -and $swap.cameraChecks.Count -eq 1) 'Expected topology not detected.'
Assert-True (-not $swap.retirementAllowed -and -not $swap.executionAllowed -and $swap.cameraChecks[0].preMovePlayback -eq 'not-tested') 'Matching topology must not authorize retirement.'
$planned = New-RoleSwapAssessment -Origin $beforeRole -Destination $destinationRole -OldRecorderId $oldRecorder
Assert-True ($planned.topologyComparison -eq 'not-performed' -and -not $planned.retirementAllowed) 'Baseline-only planning must stay blocked.'
Assert-Throws { New-RoleSwapAssessment -Origin $beforeRole -Destination $destinationRole -OldRecorderId $oldRecorder -NewRecorderId $oldRecorder } 'Duplicate recorder identity must fail.'
$missing = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder),(New-FixtureRecorder -Id $newRecorder))
$bad = New-RoleSwapAssessment -Origin $beforeRole -Destination $destinationRole -OldRecorderId $oldRecorder -NewRecorderId $newRecorder -AfterProfile $missing
Assert-True ($bad.topologyComparison -eq 'differences-detected' -and @($bad.topologyIssues | Where-Object { $_ -match 'Camera missing' }).Count -eq 1) 'Missing camera must be detected.'
$duplicate = New-FixtureRoleProfile -HostName 'FIX-A' -Role Origin -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unit)),(New-FixtureRecorder -Id $newRecorder -Units @($unit)))
Assert-Throws { Get-RoleSwapTopology -Profile $duplicate } 'Duplicate hardware GUID must fail.'
Write-Host 'All role swap assessment assertions passed.'

# Phase 09A: binding tests with synthetic evidence; never launch a real installer.
Write-Host 'START: phase 09A'
Import-Module (Join-Path $root 'src/Integration.psm1')
Import-Module (Join-Path $root 'src/InstallerDiscovery.psm1')
$manifestHash = 'B' * 64
$testManifest = [pscustomobject]@{
    sqlServer = 'FIXTURE-SQL'
    sqlBackups = @([pscustomobject]@{ database = 'Surveillance' })
}
$lab = [pscustomobject]@{
    schemaVersion = 1; status = 'laboratory-sql-checks-passed'; productionApproved = $false
    manifestSha256 = $manifestHash; laboratoryServer = 'FIXTURE-LAB'
    databases = @([pscustomobject]@{
        originalDatabase = 'Surveillance'; laboratoryDatabase = ('DMS_LAB_' + ('a' * 32) + '_0001')
        checkDb = 'passed'; status = 'restored-restricted'
    })
}
Assert-True (Test-LabReportBinding -Report $lab -Manifest $testManifest -ManifestHash $manifestHash) 'Expected lab evidence binding.'
Assert-Throws { Test-LabReportBinding -Report $lab -Manifest $testManifest -ManifestHash ('C' * 64) } 'Wrong package must be rejected.'
$lab.databases[0].checkDb = 'failed'
Assert-Throws { Test-LabReportBinding -Report $lab -Manifest $testManifest -ManifestHash $manifestHash } 'Failed integrity check must be rejected.'
$lab.databases[0].checkDb = 'passed'
$lab.databases += $lab.databases[0]
Assert-Throws { Test-LabReportBinding -Report $lab -Manifest $testManifest -ManifestHash $manifestHash } 'Duplicate/incomplete coverage must fail.'
$argument = New-InstallerDiscoveryArgument -Folder 'C:\Lab Folder\generated'
Assert-True ($argument -ceq '--generateargsfile="C:\Lab Folder\generated"') 'Argument must be exact and quoted.'
Assert-Throws { New-InstallerDiscoveryArgument -Folder 'C:\Lab" --quiet' } 'Argument injection must fail.'
Assert-Throws { New-InstallerDiscoveryArgument -Folder '\\remote\share' } 'Remote path must fail.'
Write-Host 'All integration and discovery argument assertions passed.'

# Phase 09B: synthetic XML and command construction. No real installation.
Write-Host 'START: phase 09B'
Import-Module (Join-Path $root 'src/InstallerConfiguration.psm1')
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $temp
    $template = Join-Path $temp 'template.xml'
    $edited = Join-Path $temp 'edited.xml'
    $fixtureXml = '<CommandLineArguments xmlns="urn:fixture"><InstallEnvironment><Parameters><KeyValueParametersOfStringString><Value>old</Value><Key>TARGETDIR</Key></KeyValueParametersOfStringString><KeyValueParametersOfStringString><Value></Value><Key>ENCRYPTEDPASSWORD</Key></KeyValueParametersOfStringString></Parameters></InstallEnvironment></CommandLineArguments>'
    [IO.File]::WriteAllText($template,$fixtureXml)
    [IO.File]::WriteAllText($edited,$fixtureXml.Replace('>old<','>new<'))
    $comparison = Compare-InstallerArgumentFiles -Template $template -Reviewed $edited
    Assert-True ($comparison.changedKeys.Count -eq 1 -and $comparison.changedKeys[0] -eq 'TARGETDIR' -and -not $comparison.executionAllowed) 'Reviewed value-only edit not recognized.'
    Assert-True (-not $comparison.valuesExported) 'Values must not be exported.'
    [IO.File]::WriteAllText($edited,$fixtureXml.Replace('TARGETDIR','NEW_KEY'))
    Assert-Throws { Compare-InstallerArgumentFiles -Template $template -Reviewed $edited } 'Unknown parameter rejected.'
    [IO.File]::WriteAllText($edited,$fixtureXml.Replace('<Value></Value>','<Value>synthetic-password</Value>'))
    Assert-Throws { Compare-InstallerArgumentFiles -Template $template -Reviewed $edited } 'Nonempty password rejected.'
    [IO.File]::WriteAllText($edited,$fixtureXml.Replace('urn:fixture','urn:other'))
    Assert-Throws { Compare-InstallerArgumentFiles -Template $template -Reviewed $edited } 'Namespace mutation rejected.'
    [IO.File]::WriteAllText($edited,('<!DOCTYPE CommandLineArguments [<!ENTITY test "unsafe">]>' + $fixtureXml))
    Assert-Throws { Compare-InstallerArgumentFiles -Template $template -Reviewed $edited } 'DTD rejected.'
    [IO.File]::WriteAllText($edited,$fixtureXml.Replace('ENCRYPTEDPASSWORD','TARGETDIR'))
    Assert-Throws { Compare-InstallerArgumentFiles -Template $template -Reviewed $edited } 'Duplicate keys rejected.'
}
finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force } }
$installArgs = New-LabInstallationArguments -ArgumentsPath 'C:\Lab Folder\reviewed.xml' -LicensePath 'C:\Lab Folder\trial.lic'
Assert-True ($installArgs -ceq '--quiet --arguments="C:\Lab Folder\reviewed.xml" --license="C:\Lab Folder\trial.lic"') 'Vendor command construction incorrect.'
Assert-Throws { New-LabInstallationArguments -ArgumentsPath 'C:\Lab" --quiet.xml' -LicensePath 'C:\Lab\trial.lic' } 'Argument injection must fail.'
Assert-Throws { New-LabInstallationArguments -ArgumentsPath 'C:\Lab\a.xml' -LicensePath '\\server\share\trial.lic' } 'Remote license path must fail.'
Write-Host 'All installation configuration assertions passed.'

# Phase 09C: pure file mapping, registered versions and topology comparison.
Write-Host 'START: phase 09C'
Import-Module (Join-Path $root 'src/ManagementRestoreLab.psm1')
Import-Module (Join-Path $root 'src/ManagementValidation.psm1')
$sourceFiles = @(
    [pscustomobject]@{ LogicalName = 'OriginalData'; Type = 'D'; Size = 1024; IsPresent = $true },
    [pscustomobject]@{ LogicalName = 'OriginalLog'; Type = 'L'; Size = 1024; IsPresent = $true }
)
$targetFiles = @(
    [pscustomobject]@{ type = 'D'; physicalPath = 'C:\Lab\Surveillance.mdf' },
    [pscustomobject]@{ type = 'L'; physicalPath = 'C:\Lab\Surveillance.ldf' }
)
$map = @(New-ManagementRestoreMapping -SourceFiles $sourceFiles -TargetFiles $targetFiles)
Assert-True ($map.Count -eq 2 -and $map[0].logicalName -eq 'OriginalData' -and $map[0].targetPath -eq $targetFiles[0].physicalPath) 'Lab mapping must retain only target paths.'
Assert-Throws { New-ManagementRestoreMapping -SourceFiles @($sourceFiles[0]) -TargetFiles $targetFiles } 'Unsupported file count must fail.'
$sourceFiles[0].IsPresent = $false
Assert-Throws { New-ManagementRestoreMapping -SourceFiles $sourceFiles -TargetFiles $targetFiles } 'Absent file must fail.'
$sourceFiles[0].IsPresent = $true
$targetFiles[0].physicalPath = '\\server\share\data.mdf'
Assert-Throws { New-ManagementRestoreMapping -SourceFiles $sourceFiles -TargetFiles $targetFiles } 'Remote path must fail.'
$versionProfile = {
    param([string]$Version)
    [pscustomobject]@{ probes = @([pscustomobject]@{ name = 'products'; status = 'ok'; data = @([pscustomobject]@{ DisplayName = 'Milestone XProtect Management Server'; DisplayVersion = $Version }) }) }
}
$originalVersion = & $versionProfile '24.2.1'
$matchingVersion = & $versionProfile '24.2.1'
$differentVersion = & $versionProfile '25.1.0'
Assert-True ((Assert-RegisteredManagementVersion -Origin $originalVersion -Lab $matchingVersion) -eq '24.2.1') 'Matching version expected.'
Assert-Throws { Assert-RegisteredManagementVersion -Origin $originalVersion -Lab $differentVersion } 'Different registered version must fail.'
$afterManagement = New-FixtureRoleProfile -HostName 'FIX-LAB' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unit)),(New-FixtureRecorder -Id $otherRecorder))
$restoreEvidence = [pscustomobject]@{
    schemaVersion = 1; status = 'lab-configuration-sql-restored'; productionApproved = $false
    checkDb = 'passed'; manifestSha256 = ('D' * 64); host = 'FIX-LAB'
}
$validation = New-ManagementValidationReport -Origin $beforeRole -After $afterManagement -RestoreReport $restoreEvidence -ExpectedManifestHash ('D' * 64)
Assert-True ($validation.status -eq 'observed-configuration-matches-review-required' -and -not $validation.upgradeApproved) 'Matching topology cannot authorize upgrade.'
$afterMissing = New-FixtureRoleProfile -HostName 'FIX-LAB' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder),(New-FixtureRecorder -Id $otherRecorder))
$validation = New-ManagementValidationReport -Origin $beforeRole -After $afterMissing -RestoreReport $restoreEvidence -ExpectedManifestHash ('D' * 64)
Assert-True ($validation.status -eq 'configuration-differences-detected' -and $validation.issues.Count -eq 2) 'Missing hardware and camera must be reported.'
Assert-Throws { New-ManagementValidationReport -Origin $beforeRole -After $afterManagement -RestoreReport $restoreEvidence -ExpectedManifestHash ('E' * 64) } 'Wrong package hash must fail.'
$preflightFixture = [pscustomobject]@{
    schemaVersion=1; status='restore-preflight-checks-passed-review-required'; restorePerformed=$false; productionApproved=$false; backupCheckpointCreated=$false
    host='FIX-LAB'; sqlServer='FIX-LAB\SQL'; database='Surveillance'; manifestSha256=('A'*64); registeredManagementVersion='24.2.1'
    targetDatabaseId=5; targetCreateDate='2026-12-09T00:00:00.0000000'; installationIntentSha256=('B'*64); sourceBackupSha256=('C'*64); destinationProfileSha256=('D'*64); mapping=$map
}
$reviewedFixture = $preflightFixture | ConvertTo-Json -Depth 8 | ConvertFrom-Json
Assert-True (Assert-ManagementRestorePreflightBinding -Reviewed $reviewedFixture -Current $preflightFixture) 'Exact preflight binding expected.'
$reviewedFixture.targetDatabaseId = 6
Assert-Throws { Assert-ManagementRestorePreflightBinding -Reviewed $reviewedFixture -Current $preflightFixture } 'Changed database identity must fail.'
$reviewedFixture.targetDatabaseId = 5
$reviewedFixture.mapping[0].targetPath = 'C:\Different.mdf'
Assert-Throws { Assert-ManagementRestorePreflightBinding -Reviewed $reviewedFixture -Current $preflightFixture } 'Changed mapping must fail.'
$unknownUnit = $unit | ConvertTo-Json -Depth 8 | ConvertFrom-Json
$unknownUnit.cameras[0].PSObject.Properties.Remove('recordingEnabled')
$unknownOrigin = New-FixtureRoleProfile -HostName 'FIX-A' -Role Origin -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unknownUnit)),(New-FixtureRecorder -Id $otherRecorder))
$unknownAfter = New-FixtureRoleProfile -HostName 'FIX-LAB' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unknownUnit)),(New-FixtureRecorder -Id $otherRecorder))
$unknownValidation = New-ManagementValidationReport -Origin $unknownOrigin -After $unknownAfter -RestoreReport $restoreEvidence -ExpectedManifestHash ('D' * 64)
Assert-True ($unknownValidation.status -eq 'configuration-differences-detected' -and $unknownValidation.issues.Count -eq 2) 'Two unknown camera states must never count as matching.'
Write-Host 'All management restore planning assertions passed.'

# Phase 09D: explicit hop and hardware-batch contracts, no installer/API mutations.
Write-Host 'START: phase 09D'
Import-Module (Join-Path $root 'src/UpgradeRehearsal.psm1')
Import-Module (Join-Path $root 'src/RecorderTransition.psm1')
Assert-Throws { Assert-UpgradeHop -Catalog $catalog -Edition 'Professional+' -From '2024 R2' -To '2026 R2' -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10) } 'Unverified hop must fail.'
Assert-Throws { Assert-UpgradeHop -Catalog $fixtureCatalog -Edition 'Professional+' -From '2024 R2' -To '2026 R2' -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10) } 'Skipping intermediate hop must fail.'
$hop = Assert-UpgradeHop -Catalog $fixtureCatalog -Edition 'Professional+' -From '2024 R2' -To '2025 R2' -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10)
Assert-True ($hop.releases.Count -eq 2) 'Synthetic documented hop expected.'
Assert-Throws { Assert-UpgradeHop -Catalog $fixtureCatalog -Edition 'Professional+' -From '2024 R2' -To '2025 R2' -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(10) } 'Missing runtime must fail.'
$batchBefore = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unit)),(New-FixtureRecorder -Id $newRecorder),(New-FixtureRecorder -Id $otherRecorder))
$batch = New-RecorderBatchAssessment -Before $batchBefore -After $afterRole -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -HardwareIds @($hw)
Assert-True ($batch.status -eq 'batch-topology-matches-review-required' -and -not $batch.retirementAllowed -and $batch.cameraChecks.Count -eq 1) 'Matching batch must not approve retirement.'
Assert-Throws { New-RecorderBatchAssessment -Before $batchBefore -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -HardwareIds @($hw,$hw) } 'Duplicate selection rejected.'
Assert-Throws { New-RecorderBatchAssessment -Before $batchBefore -SourceRecorder $newRecorder -TargetRecorder $oldRecorder -HardwareIds @($hw) } 'Wrong hardware owner rejected.'
$batch = New-RecorderBatchAssessment -Before $batchBefore -After $missing -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -HardwareIds @($hw)
Assert-True ($batch.status -eq 'batch-differences-detected') 'Missing unrelated recorder and devices detected.'
Write-Host 'All upgrade and recorder batch assertions passed.'

# Phase 09E: synthetic journal, no installer/SQL invocation.
Write-Host 'START: phase 09E'
Import-Module (Join-Path $root 'src/LabCoordinator.psm1')
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $temp
    $configPath = Join-Path $temp 'lab-coordinator.json'
    Write-MigrationJson -Path $configPath -Data ([pscustomobject]@{
        schemaVersion=1; mode='IsolatedSameVersionLab'; host=$env:COMPUTERNAME
        originHost=('FIX-' + [guid]::NewGuid().ToString('N')); destinationHost=('FIX-' + [guid]::NewGuid().ToString('N'))
        productionApproved=$false
    })
    $status = Get-LabCoordinatorStatus -Folder $temp
    Assert-True ($status.nextStep.id -eq 'prepare' -and $status.status -eq 'pending' -and -not $status.productionApproved) 'Initial lab stage incorrect.'
    Assert-Throws { Invoke-LabCoordinatorStep -Folder $temp -Step install -Confirm:$false } 'Coordinator must reject skipped stages before dispatch.'
    $intentPath = Join-Path $temp 'stage-prepare-intent.json'
    Write-MigrationJson -Path $intentPath -Data ([pscustomobject]@{
        step='prepare'; configSha256=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash; productionApproved=$false
    })
    $status = Get-LabCoordinatorStatus -Folder $temp
    Assert-True ($status.status -eq 'recovery-required') 'Interrupted intent must block retry.'
    Assert-Throws { Invoke-LabCoordinatorStep -Folder $temp -Step prepare -Confirm:$false } 'Interrupted stage cannot repeat.'
    $artifact = Join-Path $temp 'integration-dossier.json'
    Write-MigrationJson -Path $artifact -Data ([pscustomobject]@{ status='correlated-preparation-only'; productionApproved=$false })
    $resultPath = Join-Path $temp 'stage-prepare-result.json'
    Write-MigrationJson -Path $resultPath -Data ([pscustomobject]@{
        step='prepare'; intentSha256=(Get-FileHash -LiteralPath $intentPath -Algorithm SHA256).Hash
        status='module-returned'; artifactPath=$artifact; artifactSha256=(Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash
        productionApproved=$false
    })
    $status = Get-LabCoordinatorStatus -Folder $temp
    Assert-True ($status.status -eq 'awaiting-review') 'Expected review gate.'
    Assert-Throws { Register-LabCoordinatorReview -Folder $temp -Step prepare -ExpectedResultHash ('F' * 64) -EvidenceFile $artifact } 'Stale review hash rejected.'
    Register-LabCoordinatorReview -Folder $temp -Step prepare -ExpectedResultHash $status.nextStep.resultSha256 -EvidenceFile $artifact
    $status = Get-LabCoordinatorStatus -Folder $temp
    Assert-True ($status.nextStep.id -eq 'discover' -and $status.steps[0].status -eq 'reviewed') 'Reviewed stage must advance.'
    $lock = [IO.File]::Open((Join-Path $temp 'lab-coordinator.lock'),[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    try { Assert-Throws { Get-LabCoordinatorStatus -Folder $temp } 'Concurrent access must fail.' }
    finally { $lock.Dispose() }
    Stop-LabCoordinatorRun -Folder $temp -EvidenceFile $artifact
    $status = Get-LabCoordinatorStatus -Folder $temp
    Assert-True ($status.status -eq 'abandoned' -and $null -eq $status.nextStep) 'Abandoned flow must be terminal.'
    Assert-Throws { Invoke-LabCoordinatorStep -Folder $temp -Step discover -Confirm:$false } 'Abandoned flow cannot execute.'
    [IO.File]::AppendAllText($artifact,' ')
    Assert-Throws { Get-LabCoordinatorStatus -Folder $temp } 'Changed module evidence must fail.'
}
finally { if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force } }
Write-Host 'All lab coordinator journal assertions passed.'

# Phase 09F: single-release array shape and invalid local path guards.
Write-Host 'START: phase 09F'
$same = New-UpgradeAssessment -Catalog $catalog -Edition 'Professional+' -Source '2024 R2' -Target '2024 R2' -Installers @() -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8)
Assert-True (@($same.requiredInstallerReleases).Count -eq 1 -and @($same.installerChecks).Count -eq 1 -and -not $same.executionAllowed) 'Same-release assessment must remain a one-item blocked assessment.'
Import-Module (Join-Path $root 'src/BackupPackage.psm1')
Assert-Throws { Assert-PackageLocalPath -Path 'C:\Lab\file.json:stream' } 'Alternate data stream rejected.'
Assert-Throws { Assert-PackageLocalPath -Path '\\server\share\file.json' } 'UNC path rejected.'
Write-Host 'All distribution-adjacent assertions passed.'

# Phase 10A: regressions using synthetic inputs only.
Write-Host 'START: phase 10A'
Import-Module (Join-Path $root 'src/XProtectInventory.psm1')
$emptyCollection = @(ConvertFrom-XProtectCollectionResponse -Response ([pscustomobject]@{ data=@() }))
Assert-True ($emptyCollection.Count -eq 0) 'Empty API collection must not become a phantom device.'
$oneCollection = @(ConvertFrom-XProtectCollectionResponse -Response ([pscustomobject]@{ data=@([pscustomobject]@{ id='fixture' }) }))
Assert-True ($oneCollection.Count -eq 1 -and $oneCollection[0].id -eq 'fixture') 'Single API collection item must survive.'
Assert-Throws { ConvertFrom-XProtectCollectionResponse -Response ([pscustomobject]@{ data=$null }) } 'Null collection must fail.'
Assert-Throws { ConvertFrom-XProtectCollectionResponse -Response ([pscustomobject]@{ data=@(); next='https://fixture.invalid' }) } 'Unreviewed pagination must fail.'
$branchCatalog = [pscustomobject]@{
    releases=$catalog.releases
    routes=@(
        [pscustomobject]@{ edition='Professional+'; from='2024 R2'; to='2026 R2'; status='vendor-documented'; source='https://doc.milestonesys.com/test-fixture'; conditions='Synthetic only' }
        [pscustomobject]@{ edition='Professional+'; from='2024 R2'; to='2025 R2'; status='vendor-documented'; source='https://doc.milestonesys.com/test-fixture'; conditions='Synthetic only' }
    )
}
$branchRoute = Find-DocumentedUpgradeRoute -Catalog $branchCatalog -Edition 'Professional+' -Source '2024 R2' -Target '2025 R2'
Assert-True ($branchRoute.status -eq 'documented-review-required' -and $branchRoute.releases[-1] -eq '2025 R2') 'Later valid edge must not hide the requested route.'
$emptyProfile = [pscustomobject]@{ schemaVersion=1; computerName='FIX-EMPTY'; operatorRole='Origin'; detectedRoles=@('ManagementServer'); status='collected'; probes=@(); advancedProbes=@() }
$emptyPlan = New-MigrationPlan -Origin $emptyProfile -Destination $destination -Operation Migrate -SourceInstaller $installer
Assert-True (@($emptyPlan.blockers | Where-Object { $_ -match 'missing, incomplete or ambiguous on FIX-EMPTY' }).Count -eq 2) 'Empty advanced inventory must keep both required probes blocked.'
Write-Host 'All stabilization regression assertions passed.'


# Phase 10D: synthetic functional evidence; no real XProtect or SQL.
Write-Host 'START: phase 10D evidence'
Import-Module (Join-Path $root 'src/FunctionalEvidence.psm1')
$functionalBasis = [pscustomobject]@{
    configSha256=('A'*64); validationSha256=('B'*64); manifestSha256=('C'*64); host='FIX-LAB'; siteId=$site
    productionApproved=$false; recorders=@($oldRecorder)
    cameras=@([pscustomobject]@{id=$cam; recorderId=$oldRecorder; enabled=$true; recordingEnabled=$true})
}
$functionalTemplate = New-LabFunctionalTemplate -Basis $functionalBasis
Assert-True ($functionalTemplate.checks.Count -eq 12 -and @($functionalTemplate.checks | Where-Object result -ne 'not-tested').Count -eq 0) 'Required functional checks must start untested.'
$evidenceTemp = Join-Path ([IO.Path]::GetTempPath()) ('DMS-FUNCTIONAL-' + [guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $evidenceTemp
    $results = $functionalTemplate | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $results.operator = 'Synthetic fixture'
    $assessment = Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp
    Assert-True ($assessment.counts.pending -eq 12 -and $assessment.status -eq 'functional-checks-pending') 'Untested checks must remain pending.'
    $results.checks[0].result = 'passed'
    Assert-Throws { Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp } 'Pass without evidence rejected.'
    $evidence = Join-Path $evidenceTemp 'fixture.txt'
    [IO.File]::WriteAllText($evidence,'Synthetic only, no XProtect test.')
    $hash = (Get-FileHash -LiteralPath $evidence -Algorithm SHA256).Hash
    foreach ($check in $results.checks) { $check.result='passed'; $check.evidenceFile='fixture.txt'; $check.evidenceSha256=$hash }
    $assessment = Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp
    Assert-True ($assessment.status -eq 'operator-reported-checks-complete-review-required' -and -not $assessment.productionApproved -and -not $assessment.retirementAllowed) 'Complete operator evidence cannot authorize production.'
    $results.checks[0].result = 'failed'
    $assessment = Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp
    Assert-True ($assessment.counts.failed -eq 1 -and $assessment.status -eq 'functional-failures-reported') 'Failures must remain visible.'
    $results.checks[0].evidenceFile = '..\fixture.txt'
    Assert-Throws { Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp } 'Traversal rejected.'
    $results.checks[0].evidenceFile = 'fixture.txt'
    [IO.File]::AppendAllText($evidence,'changed')
    Assert-Throws { Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp } 'Modified evidence rejected.'
    $results = $functionalTemplate | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $results.operator = 'Synthetic fixture'
    $results.checks = @($results.checks | Select-Object -Skip 1)
    Assert-Throws { Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp } 'Missing required check rejected.'
    $results = $functionalTemplate | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $results.operator = 'Synthetic fixture'
    $results.validationSha256 = ('F'*64)
    Assert-Throws { Test-LabFunctionalEvidence -Template $functionalTemplate -Results $results -EvidenceFolder $evidenceTemp } 'Wrong validation report rejected.'
}
finally { if (Test-Path -LiteralPath $evidenceTemp) { Remove-Item -LiteralPath $evidenceTemp -Recurse -Force } }
Write-Host 'All functional evidence assertions passed.'


# Phase 10E.1: sequential recorder observation journal (synthetic profiles only).
Write-Host 'START: phase 10E recorder sequence'
Import-Module (Join-Path $root 'src/RecorderMoveSequence.psm1')
$unit2 = $unit | ConvertTo-Json -Depth 8 | ConvertFrom-Json
$unit2.hardware.id = [guid]::NewGuid().ToString()
$unit2.cameras[0].id = [guid]::NewGuid().ToString()
$sequenceBefore = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @(
    (New-FixtureRecorder -Id $oldRecorder -Units @($unit,$unit2)),(New-FixtureRecorder -Id $newRecorder),(New-FixtureRecorder -Id $otherRecorder))
$sequenceBefore | Add-Member -NotePropertyName schemaVersion -NotePropertyValue 1
$sequence = New-RecorderMoveSequence -Before $sequenceBefore -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -BatchSize 5
Assert-True ($sequence.batches.Count -eq 2 -and $sequence.batches[0].hardwareIds.Count -eq 1 -and $sequence.hardwareCount -eq 2) 'Single hardware pilot required.'
$pilotId = $sequence.batches[0].hardwareIds[0]
$pilot = @(@($unit,$unit2) | Where-Object { $_.hardware.id -eq $pilotId })
$remaining = @(@($unit,$unit2) | Where-Object { $_.hardware.id -ne $pilotId })
$sequenceAfter = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @(
    (New-FixtureRecorder -Id $oldRecorder -Units $remaining),(New-FixtureRecorder -Id $newRecorder -Units $pilot),(New-FixtureRecorder -Id $otherRecorder))
$sequenceAfter | Add-Member -NotePropertyName schemaVersion -NotePropertyValue 1
$allMoved = New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @(
    (New-FixtureRecorder -Id $oldRecorder),(New-FixtureRecorder -Id $newRecorder -Units @($unit,$unit2)),(New-FixtureRecorder -Id $otherRecorder))
$allMoved | Add-Member -NotePropertyName schemaVersion -NotePropertyValue 1
$checkpoint = Test-RecorderMoveCheckpoint -Before $sequenceBefore -After $sequenceAfter -Sequence $sequence -CompletedBatches 1
Assert-True ($checkpoint.status -eq 'checkpoint-matches-review-required' -and $checkpoint.observedHardwareOnSource -eq 1) 'Expected pilot comparison.'
$checkpoint = Test-RecorderMoveCheckpoint -Before $sequenceBefore -After $allMoved -Sequence $sequence -CompletedBatches 1
Assert-True ($checkpoint.status -eq 'topology-differences-detected') 'Moving future hardware prematurely must fail.'
$checkpoint = Test-RecorderMoveCheckpoint -Before $sequenceBefore -After $allMoved -Sequence $sequence -CompletedBatches 2
Assert-True ($checkpoint.status -eq 'checkpoint-matches-review-required' -and -not $checkpoint.retirementAllowed) 'Empty source does not authorize retirement.'
# Phase 10E.5: a partial batch with two devices and unrelated topology intact.
$unit3=$unit | ConvertTo-Json -Depth 8 | ConvertFrom-Json
$unit3.hardware.id=[guid]::NewGuid().ToString()
$unit3.cameras[0].id=[guid]::NewGuid().ToString()
$units=@($unit,$unit2,$unit3)
$threeBefore=New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @(
    (New-FixtureRecorder -Id $oldRecorder -Units $units),(New-FixtureRecorder -Id $newRecorder),(New-FixtureRecorder -Id $otherRecorder))
$threePlan=New-RecorderMoveSequence -Before $threeBefore -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -BatchSize 5
$firstTwo=@($threePlan.batches[0].hardwareIds[0],$threePlan.batches[1].hardwareIds[0])
$threePartial=New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @(
    (New-FixtureRecorder -Id $oldRecorder -Units @($units | Where-Object { $_.hardware.id -notin $firstTwo })),
    (New-FixtureRecorder -Id $newRecorder -Units @($units | Where-Object { $_.hardware.id -in $firstTwo })),(New-FixtureRecorder -Id $otherRecorder))
$r=Get-RecorderMoveReconciliation -Before $threeBefore -Observed $threePartial -Sequence $threePlan -ReviewedBatches 1 -JournalState awaiting-observation
Assert-True ($r.status -eq 'partial-movement-stop' -and $r.counts.target -eq 1 -and $r.counts.source -eq 1 -and -not $r.automaticRetryAllowed) 'Partial batch is diagnostic only.'
$r=Get-RecorderMoveReconciliation -Before $sequenceBefore -Observed $sequenceBefore -Sequence $sequence -ReviewedBatches 0 -JournalState awaiting-observation
Assert-True ($r.status -eq 'open-batch-on-source-no-retry') 'Unmoved hardware is not proof of a failed submission.'
$r=Get-RecorderMoveReconciliation -Before $sequenceBefore -Observed $sequenceAfter -Sequence $sequence -ReviewedBatches 0 -JournalState pending
Assert-True ($r.status -eq 'movement-without-intent-stop') 'Unrecorded movement must stop.'
$r=Get-RecorderMoveReconciliation -Before $sequenceBefore -Observed $allMoved -Sequence $sequence -ReviewedBatches 0 -JournalState awaiting-observation
Assert-True ($r.status -eq 'unexpected-topology-stop') 'Movement beyond current batch must stop.'
$r=Get-RecorderMoveReconciliation -Before $sequenceBefore -Observed $allMoved -Sequence $sequence -ReviewedBatches 2 -JournalState all-batches-reviewed-no-retirement
Assert-True ($r.status -eq 'reviewed-topology-matches-history-unverified' -and -not $r.retirementAllowed) 'Completed topology cannot retire old recorder.'
Assert-Throws { Test-RecorderMoveCheckpoint -Before $sequenceBefore -After $allMoved -Sequence $sequence -CompletedBatches 0 -PartialHardwareIds $remaining[0].hardware.id } 'Partial membership must belong to current batch.'
$transitionTemp = Join-Path ([IO.Path]::GetTempPath()) ('DMS-TRANSITION-' + [guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $transitionTemp
    $beforePath = Join-Path $transitionTemp 'before.json'
    $afterPath = Join-Path $transitionTemp 'after.json'
    $allPath = Join-Path $transitionTemp 'all.json'
    Write-MigrationJson -Path $beforePath -Data $sequenceBefore
    Write-MigrationJson -Path $afterPath -Data $sequenceAfter
    Write-MigrationJson -Path $allPath -Data $allMoved
    $runner = Join-Path $root 'Start-RecorderTransition.ps1'
    $plan = & $runner -Mode Plan -OutputRoot $transitionTemp -Profile $beforePath -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -Confirmation 'ENSAYO AISLADO'
    $context = @{ JournalFolder=$plan.folder; PlanHash=$plan.planHash }
    $status = & $runner -Mode Status @context
    Assert-True ($status.status -eq 'pending' -and $status.nextBatch -eq 1) 'Initial batch must be pending.'
    Assert-Throws { & $runner -Mode HistoryTemplate @context -Profile $beforePath } 'History review requires all batches reviewed.'
    Assert-Throws { & $runner -Mode Begin @context -Profile $afterPath -Confirmation 'REGISTRAR LOTE DE ENSAYO' } 'Unexpected movement before intent rejected.'
    $opened = & $runner -Mode Begin @context -Profile $beforePath -Confirmation 'REGISTRAR LOTE DE ENSAYO'
    Assert-True ($opened.status -eq 'awaiting-observation' -and $opened.batchNumber -eq 1) 'Pilot intent expected.'
    Assert-Throws { & $runner -Mode Begin @context -Profile $beforePath -Confirmation 'REGISTRAR LOTE DE ENSAYO' } 'Open intent must block second begin.'
    $desktopWorker = Join-Path $root 'src/ui/DesktopTasks.ps1'
    $reconcile = & $runner -Mode Reconcile @context -Profile $afterPath
    Assert-True ($reconcile.status -eq 'open-batch-on-target-functional-review-required' -and (Test-Path -LiteralPath $reconcile.path) -and -not $reconcile.reconciliation.functionalCompletionVerified) 'Reconciliation persists a diagnostic only.'
    $savedCapture=Join-Path $reconcile.folder 'reconciliation-profile.json'
    Assert-True ((Get-FileHash -LiteralPath $savedCapture -Algorithm SHA256).Hash -eq $reconcile.reconciliation.observedProfileSha256) 'Observed profile preserved.'
    $status = & $runner -Mode Status @context
    Assert-True ($status.status -eq 'awaiting-observation') 'Reconciliation must not close intent.'
    $desktopReconcile = & $desktopWorker -Root $root -Task MoveJournal -InputData @{ mode='Reconcile'; folder=$plan.folder; hash=$plan.planHash; profile=$afterPath }
    Assert-True ($desktopReconcile.moveReconciliation.status -eq 'open-batch-on-target-functional-review-required' -and $desktopReconcile.moveSummary.status -eq 'awaiting-observation') 'Desktop diagnostic integration.'
    $loaded = & $desktopWorker -Root $root -Task LoadMoveReview -InputData @{ folder=$plan.folder; hash=$plan.planHash; review=''; evidence=$transitionTemp }
    Assert-True ($loaded.status -eq 'move-review-loaded' -and $loaded.moveDraft.mode -eq 'RecorderBatchReview') 'Desktop editor must load the current open batch.'
    $review = $loaded.moveDraft
    $review.operator = 'Synthetic fixture'
    $evidence = Join-Path $transitionTemp 'fixture.txt'
    [IO.File]::WriteAllText($evidence,'Synthetic only; no actual camera or recorder.')
    $hash = (Get-FileHash -LiteralPath $evidence -Algorithm SHA256).Hash
    foreach ($item in $review.checks) { $item.result='passed'; $item.evidenceFile='fixture.txt'; $item.evidenceSha256=$hash }
    $attach = & $desktopWorker -Root $root -Task AttachMoveReview -InputData @{ evidenceFolder=$transitionTemp; file=$evidence; checkId=$review.checks[0].id }
    Assert-True ($attach.status -eq 'attachment-hashed' -and $attach.moveAttachment.evidenceSha256 -eq $hash) 'Move editor attachment hash.'
    $saveData = @{ workspace=$transitionTemp; folder=$plan.folder; hash=$plan.planHash; draft=$review; evidence=$transitionTemp; confirmation='GUARDAR REVISION DE LOTE' }
    $saved = & $desktopWorker -Root $root -Task SaveMoveReview -InputData $saveData
    Assert-True ($saved.status -eq 'move-review-draft-saved') 'Desktop save must produce a valid draft.'
    $reviewPath = $saved.moveSaved
    $reopened = & $desktopWorker -Root $root -Task LoadMoveReview -InputData @{ folder=$plan.folder; hash=$plan.planHash; review=$reviewPath; evidence=$transitionTemp }
    Assert-True ($reopened.status -eq 'move-review-loaded' -and $reopened.moveDraft.checks[0].result -eq 'passed') 'Draft reopen must verify evidence.'
    $status = & $runner -Mode Status @context
    Assert-True ($status.status -eq 'awaiting-observation') 'Saving draft must not close batch.'
    $result = & $runner -Mode Record @context -Profile $afterPath -ResultsFile $reviewPath -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR RESULTADO DE ENSAYO'
    Assert-True ($result.status -eq 'reviewed' -and -not $result.retirementAllowed) 'Reviewed pilot must not approve retirement.'
    $status = & $runner -Mode Status @context
    Assert-True ($status.nextBatch -eq 2 -and $status.reviewedBatches -eq 1) 'Next batch requires completed prior review.'
    $opened = & $runner -Mode Begin @context -Profile $afterPath -Confirmation 'REGISTRAR LOTE DE ENSAYO'
    $stale = & $desktopWorker -Root $root -Task LoadMoveReview -InputData @{ folder=$plan.folder; hash=$plan.planHash; review=$reviewPath; evidence=$transitionTemp }
    Assert-True ($stale.status -eq 'desktop-error') 'Prior batch draft must not load in a new batch.'
    $review = Get-Content -LiteralPath $opened.reviewTemplate -Raw -Encoding UTF8 | ConvertFrom-Json
    $review.operator = 'Synthetic fixture'
    $reviewPath = Join-Path $transitionTemp 'review2.json'
    Write-MigrationJson -Path $reviewPath -Data $review
    $result = & $runner -Mode Record @context -Profile $allPath -ResultsFile $reviewPath -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR RESULTADO DE ENSAYO'
    Assert-True ($result.status -eq 'blocked-functional') 'Pending functional checks block even with matching topology.'
    $status = & $runner -Mode Status @context
    Assert-True ($status.status -eq 'blocked-functional' -and -not $status.retirementAllowed) 'Blocked state persists.'
    Assert-Throws { & $runner -Mode Begin @context -Profile $allPath -Confirmation 'REGISTRAR LOTE DE ENSAYO' } 'Blocked journal cannot proceed.'
    # Independent successful synthetic journal for final history sampling.
    $historyPlan=& $runner -Mode Plan -OutputRoot $transitionTemp -Profile $beforePath -SourceRecorder $oldRecorder -TargetRecorder $newRecorder -Confirmation 'ENSAYO AISLADO'
    $historyContext=@{ JournalFolder=$historyPlan.folder; PlanHash=$historyPlan.planHash }
    $dash=& $desktopWorker -Root $root -Task IntegrationStatus -InputData @{ lab=''; move=$historyPlan.folder; hash=$historyPlan.planHash }
    Assert-True ($dash.status -eq 'integration-status-observed' -and @($dash.integrationRows | Where-Object { $_.stage -eq 'Traslado' -and $_.status -eq 'pending' }).Count -eq 1) 'Dashboard observes actual journal.'
    $dash=& $desktopWorker -Root $root -Task IntegrationStatus -InputData @{ lab=''; move=$historyPlan.folder; hash='invalid' }
    Assert-True ($dash.status -eq 'desktop-error') 'Dashboard must reject incorrect hash.'
    $transitionBasis=& $runner -Mode IntegrationBasis @historyContext
    $managementBasis=[pscustomobject]@{
        host=$transitionBasis.managementHost; siteId=$transitionBasis.siteId; productionApproved=$false
        recorders=@($transitionBasis.recorders | Where-Object { $_ -ne $transitionBasis.targetRecorder })
        hardware=$transitionBasis.hardware; cameras=$transitionBasis.cameras
    }
    $cross=Compare-IntegratedMigrationBasis -Management $managementBasis -Transition $transitionBasis
    Assert-True ($cross.status -eq 'cross-stage-identities-match-review-required' -and -not $cross.productionApproved) 'Cross-stage topology matches with a new empty recorder.'
    $managementBasis.host='WRONG-HOST'
    $cross=Compare-IntegratedMigrationBasis -Management $managementBasis -Transition $transitionBasis
    Assert-True ($cross.status -eq 'cross-stage-differences-stop') 'Different management host rejected.'
    $managementBasis.host=$transitionBasis.managementHost
    $managementBasis.cameras=@($managementBasis.cameras | Select-Object -Skip 1)
    $cross=Compare-IntegratedMigrationBasis -Management $managementBasis -Transition $transitionBasis
    Assert-True ($cross.status -eq 'cross-stage-differences-stop') 'Different camera set rejected.'
    $preLoaded=& $desktopWorker -Root $root -Task LoadMoveReview -InputData @{ folder=$historyPlan.folder; hash=$historyPlan.planHash; profile=$beforePath; reviewKind='pre'; review=''; evidence=$transitionTemp }
    Assert-True ($preLoaded.moveDraft.mode -eq 'RecorderPreHistorySampleReview') 'Desktop loads pre-history template.'
    $preDraft=$preLoaded.moveDraft
    $preDraft.operator='Synthetic fixture'
    foreach ($row in $preDraft.checks) { $row.result='passed'; $row.evidenceFile='fixture.txt'; $row.evidenceSha256=$hash }
    $preSaved=& $desktopWorker -Root $root -Task SaveMoveReview -InputData @{ folder=$historyPlan.folder; hash=$historyPlan.planHash; profile=$beforePath; reviewKind='pre'; workspace=$transitionTemp; draft=$preDraft; evidence=$transitionTemp; confirmation='GUARDAR REVISION DE LOTE' }
    Assert-True ($preSaved.status -eq 'move-review-draft-saved') 'Desktop pre-history draft saved.'
    $preResult=& $desktopWorker -Root $root -Task MoveJournal -InputData @{ mode='HistoryPreAssess'; folder=$historyPlan.folder; hash=$historyPlan.planHash; profile=$beforePath; review=$preSaved.moveSaved; evidence=$transitionTemp; confirmation='REGISTRAR HISTORICO PREVIO' }
    Assert-True ($preResult.historyAssessment.status -eq 'history-pre-samples-reported-complete' -and $preResult.moveSummary.preHistoryRegistered) 'Pre-history reference registered.'
    Assert-Throws { & $runner -Mode HistoryPreAssess @historyContext -Profile $beforePath -ResultsFile $preSaved.moveSaved -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR HISTORICO PREVIO' } 'Pre-history reference cannot be replaced.'
    $profiles=@($beforePath,$afterPath,$allPath)
    for ($i=0; $i -lt 2; $i++) {
        $openHistory=& $runner -Mode Begin @historyContext -Profile $profiles[$i] -Confirmation 'REGISTRAR LOTE DE ENSAYO'
        $batchReview=Get-Content -LiteralPath $openHistory.reviewTemplate -Raw -Encoding UTF8 | ConvertFrom-Json
        $batchReview.operator='Synthetic fixture'
        foreach ($row in $batchReview.checks) { $row.result='passed'; $row.evidenceFile='fixture.txt'; $row.evidenceSha256=$hash }
        $batchReviewPath=Join-Path $transitionTemp ('history-batch-'+$i+'.json')
        Write-MigrationJson -Path $batchReviewPath -Data $batchReview
        $batchResult=& $runner -Mode Record @historyContext -Profile $profiles[$i+1] -ResultsFile $batchReviewPath -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR RESULTADO DE ENSAYO'
        Assert-True ($batchResult.status -eq 'reviewed') 'Complete synthetic batch for history.'
    }
    Assert-Throws { & $runner -Mode HistoryTemplate @historyContext -Profile $afterPath } 'Current topology must match full migration.'
    Assert-Throws { & $runner -Mode HistoryPreTemplate @historyContext -Profile $allPath } 'Late pre-history capture forbidden.'
    $completedBasis=& $runner -Mode IntegrationBasis @historyContext
    Assert-True ($completedBasis.status -eq 'all-batches-reviewed-no-retirement' -and $completedBasis.reviewedBatches -eq 2 -and $completedBasis.lastResultSha256 -match '\A[A-Fa-f0-9]{64}\z') 'Completed transition basis retains reviewed result identity.'
    $postLoaded=& $desktopWorker -Root $root -Task LoadMoveReview -InputData @{ folder=$historyPlan.folder; hash=$historyPlan.planHash; profile=$allPath; reviewKind='post'; review=''; evidence=$transitionTemp }
    Assert-True ($postLoaded.moveDraft.mode -eq 'RecorderHistorySampleReview') 'Desktop loads post-history template.'
    $historyTemplate=& $runner -Mode HistoryTemplate @historyContext -Profile $allPath
    $historyReview=Get-Content -LiteralPath $historyTemplate.path -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True ($historyReview.mode -eq 'RecorderHistorySampleReview' -and @($historyReview.checks | Where-Object id -like '*-old-early').Count -eq $sequence.cameraCount) 'Every moved camera has a historical sample.'
    $historyReview.operator='Synthetic fixture'
    $pendingPath=Join-Path $transitionTemp 'history-pending.json'
    Write-MigrationJson -Path $pendingPath -Data $historyReview
    $historyResult=& $runner -Mode HistoryAssess @historyContext -Profile $allPath -ResultsFile $pendingPath -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR MUESTREO HISTORICO'
    Assert-True ($historyResult.status -eq 'history-samples-pending' -and -not $historyResult.historyAssessment.retirementAllowed) 'Pending samples cannot certify history.'
    foreach ($row in $historyReview.checks) { $row.result='passed'; $row.evidenceFile='fixture.txt'; $row.evidenceSha256=$hash }
    $historyPath=Join-Path $transitionTemp 'history-complete.json'
    Write-MigrationJson -Path $historyPath -Data $historyReview
    $historyResult=& $runner -Mode HistoryAssess @historyContext -Profile $allPath -ResultsFile $historyPath -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR MUESTREO HISTORICO'
    Assert-True ($historyResult.status -eq 'history-samples-reported-complete-independent-review-required' -and -not $historyResult.historyAssessment.fullHistoricalCoverageVerified -and -not $historyResult.historyAssessment.retirementAllowed) 'Sampling cannot authorize retirement.'
    Assert-True ($historyResult.historyAssessment.sampleComparison.baselineAvailable -and @($historyResult.historyAssessment.sampleComparison.rows).Count -eq (5*$sequence.cameraCount) -and -not $historyResult.historyAssessment.sampleComparison.sameIntervalVerified) 'Matched check IDs are not verified playback intervals.'
    $historyReview.validationSha256=('0'*64)
    $badHistory=Join-Path $transitionTemp 'history-wrong-basis.json'
    Write-MigrationJson -Path $badHistory -Data $historyReview
    Assert-Throws { & $runner -Mode HistoryAssess @historyContext -Profile $allPath -ResultsFile $badHistory -EvidenceFolder $transitionTemp -Confirmation 'REGISTRAR MUESTREO HISTORICO' } 'Wrong history basis rejected.'
    [IO.File]::AppendAllText($evidence,'changed')
    Assert-Throws { & $runner -Mode Status @context } 'Changed prior evidence must invalidate journal review.'
}
finally { if (Test-Path -LiteralPath $transitionTemp) { Remove-Item -LiteralPath $transitionTemp -Recurse -Force } }
Write-Host 'All recorder sequence assertions passed.'
# 10E.4: documented GET task advertisement, not an actual API or POST.
Import-Module (Join-Path $root 'src/XProtectInventory.psm1') -ErrorAction Stop
$capHardware = [guid]::NewGuid()
$capSource = [guid]::NewGuid()
$capTarget = [guid]::NewGuid()
$cap = [pscustomobject]@{ data=[pscustomobject]@{ relations=[pscustomobject]@{
    self=[pscustomobject]@{ type='hardware'; id=$capHardware.ToString() }
    parent=[pscustomobject]@{ type='recordingServers'; id=$capSource.ToString() }
} }; tasks=@([pscustomobject]@{ id='MoveHardware'; displayName='Synthetic' }) }
$probe = ConvertFrom-XProtectMoveCapability -Response $cap -HardwareId $capHardware -SourceRecorder $capSource -TargetRecorder $capTarget
Assert-True ($probe.taskAdvertised -and -not $probe.executionAllowed -and -not $probe.parameterSchemaVerified -and $probe.documentedTargetReference -eq ('recordingServers/' + $capTarget.ToString())) 'Advertised task is not execution authorization.'
$cap.tasks = @()
$probe = ConvertFrom-XProtectMoveCapability -Response $cap -HardwareId $capHardware -SourceRecorder $capSource -TargetRecorder $capTarget
Assert-True (-not $probe.taskAdvertised -and -not $probe.executionAllowed) 'Missing task blocks.'
$cap.tasks = @([pscustomobject]@{ id='MoveHardware' },[pscustomobject]@{ id='MoveHardware' })
Assert-Throws { ConvertFrom-XProtectMoveCapability -Response $cap -HardwareId $capHardware -SourceRecorder $capSource -TargetRecorder $capTarget } 'Duplicate task blocked.'
$cap.tasks = @([pscustomobject]@{ id='MoveHardware' })
$cap.data.relations.parent.id = $capTarget.ToString()
Assert-Throws { ConvertFrom-XProtectMoveCapability -Response $cap -HardwareId $capHardware -SourceRecorder $capSource -TargetRecorder $capTarget } 'Wrong source ownership blocked.'
Write-Host 'Read-only move capability assertions passed.'

# 10E.4.2: synthetic submission and polling contracts. No network.
$request=New-XProtectMoveRequest -HardwareId $capHardware -SourceRecorder $capSource -TargetRecorder $capTarget
Assert-True ($request.method -eq 'POST' -and $request.route -eq ('/hardware/'+$capHardware.ToString()+'?task=MoveHardware') -and $request.body.destinationRecordingServer -ceq ('recordingServers/'+$capTarget.ToString()) -and -not $request.executionAllowed) 'Candidate request never authorizes execution.'
$taskSite=[guid]::NewGuid()
$taskResponse=[pscustomobject]@{ data=[pscustomobject]@{ state='InProgress'; progress=35; relations=[pscustomobject]@{ self=[pscustomobject]@{type='tasks'; id='33'}; parent=[pscustomobject]@{type='sites'; id=$taskSite.ToString()} } } }
$observed=ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '33' -SiteId $taskSite
Assert-True ($observed.progress -eq 35 -and $observed.status -eq 'server-task-pending') 'Progress contract.'
$taskResponse.data.state='Success'; $taskResponse.data.progress=100
$observed=ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '33' -SiteId $taskSite
Assert-True ($observed.status -eq 'server-success-observation-required' -and -not $observed.completionVerified -and -not $observed.retirementAllowed) 'Server success does not approve migration.'
Assert-Throws { ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '34' -SiteId $taskSite } 'Task identity mismatch.'
Assert-Throws { ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '../33' -SiteId $taskSite } 'Invalid task route.'
Assert-Throws { ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '33' -SiteId ([guid]::NewGuid()) } 'Site mismatch.'
$taskResponse.data.state='Completed'
Assert-Throws { ConvertFrom-XProtectMoveTask -Response $taskResponse -TaskId '33' -SiteId $taskSite } 'Unknown terminal result is uncertain.'
$fixtureRoot=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null=New-Item -ItemType Directory -Path $fixtureRoot
    foreach ($scenario in @('Accepted','TransportLost','MalformedReceipt')) {
        $fixtureHardware=[guid]::NewGuid()
        $fixtureArgs=@{ Folder=$fixtureRoot; HardwareId=$fixtureHardware; SourceRecorder=$capSource; TargetRecorder=$capTarget; Scenario=$scenario }
        $outcome=Invoke-XProtectMoveFixture @fixtureArgs
        if ($scenario -eq 'Accepted') {
            Assert-True ($outcome.status -eq 'synthetic-task-accepted' -and $outcome.taskId -eq '33' -and (Test-Path -LiteralPath $outcome.receiptPath)) 'Synthetic receipt persisted.'
        } else { Assert-True ($outcome.status -eq 'synthetic-uncertain-no-retry') 'Uncertain submission blocked.' }
        Assert-Throws { Invoke-XProtectMoveFixture @fixtureArgs } 'Existing intent blocks duplicate submission.'
    }
}
finally { if (Test-Path -LiteralPath $fixtureRoot) { Remove-Item -LiteralPath $fixtureRoot -Recurse -Force } }
Write-Host 'Synthetic move submission and task contracts passed.'

# 11D.1: documented string parameter and pilot checklist only, no live POST.
$pilotChecklist=New-RecorderApiPilotTemplate -Sequence $sequence -PlanHash ('A'*64) -IntentHash ('B'*64) -LabConfigHash ('C'*64)
Assert-True ($pilotChecklist.mode -eq 'RecorderApiPilotPreflight' -and $pilotChecklist.checks.Count -eq 8 -and @($pilotChecklist.checks | Where-Object result -ne 'not-tested').Count -eq 0 -and -not $pilotChecklist.productionApproved) 'Pilot prerequisites cannot default to passed.'
Assert-Throws { New-RecorderApiPilotTemplate -Sequence $sequence -PlanHash 'bad' -IntentHash ('B'*64) -LabConfigHash ('C'*64) } 'Pilot basis hash required.'

# 11D.3: sampled A/B service and topology states. No service changes.
Import-Module (Join-Path $root 'src/RoleCutover.psm1')
function Add-CutoverServices($Profile,[string]$Mgmt,[string]$Rec) {
    $clone=$Profile | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    $clone | Add-Member -NotePropertyName probes -NotePropertyValue @([pscustomobject]@{ name='services'; status='ok'; data=@([pscustomobject]@{Name='FixtureManagement';State=$Mgmt},[pscustomobject]@{Name='FixtureRecording';State=$Rec}) }) -Force
    $clone
}
$cutA=Add-CutoverServices $beforeRole 'Running' 'Stopped'
$cutB=Add-CutoverServices $destinationRole 'Stopped' 'Running'
$cutArgs=@{ Baseline=$beforeRole; A=$cutA; B=$cutB; HostB='FIX-B'; ManagementService='FixtureManagement'; RecordingService='FixtureRecording'; OldRecorder=$oldRecorder }
$c=Compare-RoleCutoverObservation @cutArgs
Assert-True ($c.status -eq 'before-cutover-observed' -and -not $c.executionAllowed) 'Initial A/B cutover state.'
$cutArgs.B=Add-CutoverServices $destinationRole 'Running' 'Running'
$c=Compare-RoleCutoverObservation @cutArgs
Assert-True ($c.status -eq 'stop-dual-management') 'Dual management must block.'
$cutArgs.A=Add-CutoverServices $beforeRole 'Stopped' 'Stopped'
$cutManagement=New-FixtureRoleProfile -HostName 'FIX-B' -Role Destination -Recorders @((New-FixtureRecorder -Id $oldRecorder -Units @($unit)),(New-FixtureRecorder -Id $otherRecorder))
$cutArgs.B=Add-CutoverServices $cutManagement 'Running' 'Running'
$c=Compare-RoleCutoverObservation @cutArgs
Assert-True ($c.status -eq 'management-on-b-observed-review-required') 'Management observed on B with unchanged topology.'
$cutArgs.B=Add-CutoverServices $cutManagement 'Running' 'Stopped'
$c=Compare-RoleCutoverObservation @cutArgs
Assert-True ($c.status -eq 'stop-unknown-or-intermediate') 'B recording service stopped must block.'
$cutArgs.B=Add-CutoverServices $afterRole 'Running' 'Running'
$cutArgs.A=Add-CutoverServices $beforeRole 'Stopped' 'Running'
$cutArgs.NewRecorder=$newRecorder
$c=Compare-RoleCutoverObservation @cutArgs
Assert-True ($c.status -eq 'stop-unknown-or-intermediate') 'Hardware already moved and missing storage cannot certify role cutover.'
Write-Host 'A/B cutover observation assertions passed.'

# 11D.4A: distributed upgrade worklist; no assumed compatibility.
$upgradeProfile=$cutManagement | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$upgradeProfile | Add-Member -NotePropertyName probes -NotePropertyValue @([pscustomobject]@{ name='products'; status='ok'; data=@([pscustomobject]@{ DisplayName='XProtect Management Server'; DisplayVersion='24.2.1.0' }) }) -Force
$distributedAssessment=New-UpgradeAssessment -Catalog (Read-UpgradeCatalog) -Edition 'Professional+' -Source '2024 R2' -Target '2026 R2' -Installers @() -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8,10)
$componentReview=New-UpgradeComponentReview -Assessment $distributedAssessment -Profile $upgradeProfile -ProfileHash ('A'*64) -CatalogHash ('B'*64) -SourceBuild '24.2.1.0' -TargetBuild '26.2.1.0'
Assert-True ($componentReview.route.status -eq 'route-unverified' -and -not $componentReview.upgradeApproved -and @($componentReview.components | Where-Object component -eq 'Recording Server').Count -eq 2) 'Worklist cannot infer release route.'
$wrongBuild=New-UpgradeComponentReview -Assessment $distributedAssessment -Profile $upgradeProfile -ProfileHash ('A'*64) -CatalogHash ('B'*64) -SourceBuild '24.2.9.0' -TargetBuild '26.2.1.0'
Assert-True (@($wrongBuild.issues | Where-Object { $_ -match 'differs from declared source build' }).Count -eq 1) 'Registered source build mismatch detected.'
$sameAssessment=New-UpgradeAssessment -Catalog $catalog -Edition 'Professional+' -Source '2024 R2' -Target '2024 R2' -Installers @() -WindowsServerYear 2022 -SqlServerYear 2022 -DotNetMajors @(8)
$sameReview=New-UpgradeComponentReview -Assessment $sameAssessment -Profile $upgradeProfile -ProfileHash ('A'*64) -CatalogHash ('B'*64) -SourceBuild '24.2.1.0' -TargetBuild '24.2.1.0'
Assert-True ($sameReview.route.status -eq 'same-release' -and @($sameReview.components | Where-Object status -ne 'same-release-migration-review').Count -eq 0 -and -not $sameReview.executionAllowed) 'Same release must not propose an upgrade.'
Write-Host 'Upgrade component review checks passed.'

# 11D.4B: synthetic post-upgrade comparisons and immutable review binding.
$postBefore=$upgradeProfile | ConvertTo-Json -Depth 20 | ConvertFrom-Json
foreach ($rec in $postBefore.advancedProbes[0].data.recorders) { $rec.storage=@([pscustomobject]@{id=[guid]::NewGuid().ToString(); path='D:\Fixture'; retentionTimeInDays=30}) }
$postAfter=$postBefore | ConvertTo-Json -Depth 20 | ConvertFrom-Json
$postAfter.probes[0].data[0].DisplayVersion='26.2.1.0'
$postObservation=Get-UpgradePostObservation -Review $componentReview -Before $postBefore -After $postAfter
Assert-True ($postObservation.status -eq 'target-build-observed-functional-review-required' -and -not $postObservation.upgradeApproved) 'Target build is not an upgrade certificate.'
$postTemplate=New-UpgradePostTemplate -Review $componentReview -Observation $postObservation -ReviewHash ('C'*64) -AfterHash ('D'*64)
Assert-True (@($postTemplate.checks | Where-Object id -like 'recorder-*').Count -eq 2 -and @($postTemplate.checks | Where-Object result -ne 'not-tested').Count -eq 0) 'Each recorder requires evidence.'
$unchanged=Get-UpgradePostObservation -Review $componentReview -Before $postBefore -After $postBefore
Assert-True ($unchanged.status -eq 'original-build-observed-no-retry' -and -not $unchanged.automaticRetryAllowed) 'Original build never permits blind retry.'
$postAfter.advancedProbes[0].data.recorders[0].storage[0].retentionTimeInDays=1
$changed=Get-UpgradePostObservation -Review $componentReview -Before $postBefore -After $postAfter
Assert-True ($changed.status -eq 'topology-or-storage-differences-stop' -and -not $changed.rollbackAllowed) 'Retention difference must stop.'
$postAfter.computerName='WRONG'
Assert-Throws { Get-UpgradePostObservation -Review $componentReview -Before $postBefore -After $postAfter } 'Different management host rejected.'
Write-Host 'Post-upgrade synthetic observation checks passed.'

# 11E.1: acceptance planning and evidence validation only, never real actions.
$acceptTemp=Join-Path ([IO.Path]::GetTempPath()) ('DMS-accept-'+[guid]::NewGuid().ToString('N'))
try {
    $null=New-Item -ItemType Directory -Path $acceptTemp
    $acceptRunner=Join-Path $root 'Start-LabAcceptance.ps1'
    $acceptArgs=@{ OutputRoot=$acceptTemp; HostA='LAB-A'; HostB='LAB-B'; SiteId=$site; Edition='Professional+'; SourceRelease='2024 R2'; TargetRelease='2024 R2'; SourceBuild='24.2.1.0'; TargetBuild='24.2.1.0'; DistributionHash=('A'*64); Confirmation='PLANIFICAR ENSAYO AISLADO' }
    $acceptPlan=& $acceptRunner -Mode Plan @acceptArgs
    $acceptTemplate=Get-Content -LiteralPath $acceptPlan.templatePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True ($acceptPlan.status -eq 'planned-not-executed' -and $acceptTemplate.checks.Count -eq 17 -and -not $acceptPlan.liveLabCertified) 'Same-version acceptance checklist.'
    $upgradeArgs=$acceptArgs.Clone(); $upgradeArgs.TargetRelease='2026 R2'; $upgradeArgs.TargetBuild='26.2.1.0'
    Assert-Throws { & $acceptRunner -Mode Plan @upgradeArgs } 'Same-version mode must reject changing release.'
    $upgradePlan=& $acceptRunner -Mode Plan -Scenario WithUpgrade @upgradeArgs
    $upgradeTemplate=Get-Content -LiteralPath $upgradePlan.templatePath -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-True ($upgradeTemplate.checks.Count -eq 20 -and @($upgradeTemplate.checks | Where-Object id -eq 'upgrade-route').Count -eq 1) 'Upgrade case adds explicit route evidence.'
    $acceptContext=@{ OutputRoot=$acceptTemp; PlanFile=$acceptPlan.path; PlanHash=$acceptPlan.planHash }
    $acceptTemplate.operator='Synthetic CI fixture'
    $pending=Join-Path $acceptTemp 'pending.json'
    Write-MigrationJson -Path $pending -Data $acceptTemplate
    $reviewArgs=@{ EvidenceFolder=$acceptTemp; Confirmation='REGISTRAR ENSAYO AISLADO' }
    $acceptResult=& $acceptRunner -Mode Assess @acceptContext @reviewArgs -ResultsFile $pending
    Assert-True ($acceptResult.status -eq 'reported-pending-stop' -and -not $acceptResult.liveLabCertified) 'Pending real checks stay blocked.'
    $acceptEvidence=Join-Path $acceptTemp 'fixture.txt'
    [IO.File]::WriteAllText($acceptEvidence,'Synthetic only. No actual lab.')
    foreach ($check in $acceptTemplate.checks) { $check.result='passed'; $check.evidenceFile='fixture.txt'; $check.evidenceSha256=(Get-FileHash -LiteralPath $acceptEvidence -Algorithm SHA256).Hash }
    $complete=Join-Path $acceptTemp 'complete.json'
    Write-MigrationJson -Path $complete -Data $acceptTemplate
    $acceptResult=& $acceptRunner -Mode Assess @acceptContext @reviewArgs -ResultsFile $complete
    Assert-True ($acceptResult.status -eq 'operator-reported-complete-independent-review-required' -and -not $acceptResult.productionApproved -and -not $acceptResult.liveLabCertified) 'Reported completion is not certification.'
    $acceptTemplate.checks[0].result='failed'
    $failed=Join-Path $acceptTemp 'failed.json'
    Write-MigrationJson -Path $failed -Data $acceptTemplate
    $acceptResult=& $acceptRunner -Mode Assess @acceptContext @reviewArgs -ResultsFile $failed
    Assert-True ($acceptResult.status -eq 'reported-failures-stop') 'Reported failure blocks.'
    Assert-Throws { & $acceptRunner -Mode Assess -OutputRoot $acceptTemp -PlanFile $upgradePlan.path -PlanHash $upgradePlan.planHash @reviewArgs -ResultsFile $complete } 'Different scenario evidence cannot be reused.'
    [IO.File]::AppendAllText($acceptEvidence,' changed')
    Assert-Throws { & $acceptRunner -Mode Assess @acceptContext @reviewArgs -ResultsFile $complete } 'Modified acceptance evidence rejected.'
    [IO.File]::AppendAllText($acceptPlan.path,' ')
    Assert-Throws { & $acceptRunner -Mode Template @acceptContext } 'Modified acceptance plan rejected.'
} finally { if (Test-Path -LiteralPath $acceptTemp) { Remove-Item -LiteralPath $acceptTemp -Recurse -Force } }
Write-Host 'Laboratory acceptance dossier synthetic tests passed.'

# 12A.1: assisted journal and worker; never invoke real migration operations.
$assistTemp=Join-Path ([IO.Path]::GetTempPath()) ('DMS-assist-'+[guid]::NewGuid().ToString('N'))
try {
    $null=New-Item -ItemType Directory -Path $assistTemp
    $runner=Join-Path $root 'Start-AssistedMigration.ps1'
    $worker=Join-Path $root 'src/ui/DesktopTasks.ps1'
    $plan=& $worker -Root $root -Task AssistedMigration -InputData @{mode='Plan';workspace=$assistTemp;a='LAB-A';b='LAB-B';operator='Synthetic CI';confirmation='CREAR GUIA ASISTIDA'}
    Assert-True ($plan.status -eq 'pending' -and $plan.assistSummary.rows.Count -eq 10) 'Assisted plan and worker.'
    $ctx=@{JournalFolder=$plan.folder;PlanHash=$plan.assistHash}
    Assert-Throws { & $runner -Mode Begin @ctx -StepId 'backup' -Confirmation 'REGISTRAR INTENCION' } 'Skip blocked.'
    $null=& $runner -Mode Begin @ctx -StepId 'inventory' -Confirmation 'REGISTRAR INTENCION'
    $status=& $runner -Mode Status @ctx
    Assert-True ($status.status -eq 'open-reconcile-before-action') 'Open journal resumes with reconciliation.'
    Assert-Throws { & $runner -Mode Begin @ctx -StepId 'inventory' -Confirmation 'REGISTRAR INTENCION' } 'No repeated intent.'
    $ev=Join-Path $assistTemp 'evidence.txt'
    [IO.File]::WriteAllText($ev,'Synthetic observation only.')
    Assert-Throws { & $runner -Mode Record @ctx -StepId 'inventory' -EvidenceFile $ev -Confirmation 'REGISTRAR RESULTADO' } 'Explicit result required.'
    $null=& $runner -Mode Record @ctx -StepId 'inventory' -Result Passed -EvidenceFile $ev -Confirmation 'REGISTRAR RESULTADO'
    $status=& $runner -Mode Status @ctx
    Assert-True ($status.next.id -eq 'backup' -and -not $status.executionAllowed) 'Only next step available.'
    $null=& $runner -Mode Begin @ctx -StepId 'backup' -Confirmation 'REGISTRAR INTENCION'
    $null=& $runner -Mode Record @ctx -StepId 'backup' -Result Failed -EvidenceFile $ev -Confirmation 'REGISTRAR RESULTADO'
    $status=& $runner -Mode Status @ctx
    Assert-True ($status.status -eq 'failed-stop' -and -not $status.productionApproved) 'Failure stops workflow.'
    Assert-Throws { & $runner -Mode Begin @ctx -StepId 'transfer' -Confirmation 'REGISTRAR INTENCION' } 'Failed journal cannot advance.'
    [IO.File]::AppendAllText((Join-Path $plan.folder 'inventory-evidence.txt'),'changed')
    Assert-Throws { & $runner -Mode Status @ctx } 'Changed copied evidence rejected.'
} finally { if (Test-Path -LiteralPath $assistTemp) { Remove-Item -LiteralPath $assistTemp -Recurse -Force } }
Write-Host 'Assisted workflow checks passed.'
