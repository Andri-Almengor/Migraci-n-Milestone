# Responsibility: execute only named desktop operations in a worker runspace.
# No arbitrary command text, installer execution or production mutation.
param([string]$Root,[string]$Task,[hashtable]$InputData)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($name in @('Workspace','Inventory','AdvancedInventory','Planning','BackupPackage','DestinationPreparation','WorkflowState')) {
    Import-Module (Join-Path $Root "src/$name.psm1") -ErrorAction Stop
}
$workspace = $null
if ($Task -in @('Inventory','Plan','Prepare','CreateWorkflow')) {
    $workspace = Assert-PackageLocalPath -Path $InputData.workspace
    if (-not (Test-Path -LiteralPath $workspace -PathType Container)) { throw 'Protected existing workspace required.' }
}
switch ($Task) {
    'Inventory' {
        $report = Get-MigrationInventory -Role $InputData.role
        if ($InputData.sql) { $report = Add-AdvancedMigrationInventory -Profile $report -SqlServer $InputData.sql }
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder ('inventory-{0}.json' -f $InputData.role.ToLowerInvariant())
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = "Roles observed: $($report.detectedRoles -join ', ')" }
    }
    'Plan' {
        $origin = Read-MigrationProfile -Path $InputData.origin -Role Origin
        $destination = Read-MigrationProfile -Path $InputData.destination -Role Destination
        $source = Get-InstallerEvidence -Path $InputData.source
        $target = $null
        if ($InputData.operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
            $target = Get-InstallerEvidence -Path $InputData.target
        }
        $report = New-MigrationPlan -Origin $origin -Destination $destination -Operation $InputData.operation -SourceInstaller $source -TargetInstaller $target
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'migration-plan.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'Verify' {
        $report = Test-MigrationBackupPackage -Folder $InputData.package
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.package); path = $null; status = $report.status; message = "Artifacts: $($report.artifactCount); actual restore not tested." }
    }
    'Prepare' {
        $verified = Test-MigrationBackupPackage -Folder $InputData.package
        $origin = Read-MigrationProfile -Path (Join-Path $InputData.package 'origin-profile.json') -Role Origin
        $destination = Read-MigrationProfile -Path $InputData.destination -Role Destination
        $source = Get-InstallerEvidence -Path $InputData.source
        $report = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $source -PackageVerification $verified
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'destination-preparation.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'CreateWorkflow' {
        $created = New-MigrationWorkflow -Root $workspace -PlanPath $InputData.plan -Mode $InputData.mode
        $summary = Get-MigrationWorkflowSummary -State $created.state
        return [pscustomobject]@{ folder = $created.folder; path = $null; status = $summary.status; message = 'Workflow saved.'; summary = $summary }
    }
    'LoadWorkflow' {
        $state = Get-MigrationWorkflow -Folder $InputData.folder
        $summary = Get-MigrationWorkflowSummary -State $state
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.folder); path = $null; status = $summary.status; message = "Revision: $($summary.revision)"; summary = $summary }
    }
    'LoadLabCoordinator' {
        Import-Module (Join-Path $Root 'src/LabCoordinator.psm1') -ErrorAction Stop
        $labSummary = Get-LabCoordinatorStatus -Folder $InputData.folder
        $message = @($labSummary.steps | ForEach-Object { "$($_.id): $($_.status)" }) -join [Environment]::NewLine
        return [pscustomobject]@{ folder=$labSummary.folder; path=$null; status=$labSummary.status; message=$message; labSummary=$labSummary }
    }
    default { throw 'Unsupported desktop task.' }
}
