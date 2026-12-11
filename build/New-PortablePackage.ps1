# Responsibility: build a source-only portable ZIP from tracked application paths.
# No customer workspaces, installers, licenses, or credentials are included.
[CmdletBinding()]
param([string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $root 'artifacts' }
$null = New-Item -ItemType Directory -Path $OutputDirectory -Force
$output = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$zip = Join-Path $output 'DMS-XProtect-Migration-Manager-preview.zip'
$hashPath = "$zip.sha256"
if ((Test-Path -LiteralPath $zip) -or (Test-Path -LiteralPath $hashPath)) { throw 'Output exists. Choose a new directory.' }

$paths = @('Start-Desktop.cmd','Start-Console.cmd','Start-Desktop.ps1','Start-Migration.ps1','Start-LabValidation.ps1','Start-RecorderTransition.ps1','Start-IntegrationReview.ps1','Start-RoleCutover.ps1','Start-UpgradeReview.ps1','Start-LabAcceptance.ps1','Start-AssistedMigration.ps1','README.md','AGENTS.md',
    'src/AdvancedInventory.psm1','src/BackupPackage.psm1','src/DestinationPreparation.psm1',
    'src/Integration.psm1','src/InstallerDiscovery.psm1','src/InstallerConfiguration.psm1','src/InstallerLab.psm1','src/ManagementRestoreLab.psm1','src/ManagementValidation.psm1','src/FunctionalEvidence.psm1','src/UpgradeRehearsal.psm1','src/RecorderTransition.psm1','src/RecorderMoveSequence.psm1','src/LabCoordinator.psm1','src/LabCoordinatorConsole.psm1','src/Inventory.psm1','src/Planning.psm1','src/RoleSwap.psm1','src/RoleCutover.psm1','src/RoleSwapConsole.psm1',
    'src/SqlBackup.psm1','src/SqlInventory.psm1','src/SqlRestoreLab.psm1','src/UpgradeCompatibility.psm1',
    'src/UpgradeConsole.psm1','src/WorkflowConsole.psm1','src/WorkflowDefinition.psm1','src/WorkflowState.psm1',
    'src/Workspace.psm1','src/XProtectInventory.psm1','src/ui/Desktop.psm1','src/ui/DesktopTasks.ps1',
    'src/ui/MainWindow.xaml','config/compatibility/catalog.json',
    'docs/ADVANCED-INVENTORY.md','docs/ARCHITECTURE.md','docs/BACKUP.md','docs/DESTINATION.md',
    'docs/ROADMAP.md','docs/ROLE-SWAP.md','docs/UPGRADE.md','docs/USAGE.md','docs/WORKFLOW.md','docs/DESKTOP.md','docs/INTEGRATION.md','docs/INSTALLATION.md','docs/MANAGEMENT-RESTORE.md','docs/UPGRADE-REHEARSAL.md','docs/LAB-COORDINATOR.md','docs/VALIDATION-CHECKLIST.md','docs/DISTRIBUTION.md','docs/STABILIZATION.md')
$stage = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $stage
    foreach ($relative in $paths) {
        $source = Join-Path $root $relative
        $file = Get-Item -LiteralPath $source
        if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Invalid package source: $relative" }
        $destination = Join-Path $stage $relative
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force
        [IO.File]::Copy($file.FullName,$destination,$false)
    }
    $files = @(foreach ($relative in $paths) {
        $file = Get-Item -LiteralPath (Join-Path $stage $relative)
        [pscustomobject]@{ path=$relative; bytes=$file.Length; sha256=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash }
    })
    $manifest = [pscustomobject]@{ schemaVersion=1; channel='preview'; version='0.9.27'; productionApproved=$false; files=$files }
    [IO.File]::WriteAllText((Join-Path $stage 'payload-manifest.json'),(ConvertTo-Json -InputObject $manifest -Depth 6),(New-Object Text.UTF8Encoding($false)))
    & (Join-Path $PSScriptRoot 'Test-PortablePayload.ps1') -Folder $stage
    Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -ErrorAction Stop
    $hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash
    [IO.File]::WriteAllText($hashPath, "$hash  $([IO.Path]::GetFileName($zip))")
    Write-Output $zip
}
finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
