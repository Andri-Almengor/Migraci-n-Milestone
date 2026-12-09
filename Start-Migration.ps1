# Entry point: interactive menu or explicit CLI. The only writes in phase 01
# are new local report directories. No execution mode exists for production changes.
[CmdletBinding()]
param(
    [ValidateSet('Inventory','Plan')][string]$Mode,
    [ValidateSet('Origin','Destination')][string]$Role,
    [ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation,
    [string]$OriginProfile,
    [string]$DestinationProfile,
    [string]$SourceInstaller,
    [string]$TargetInstaller,
    [string]$Workspace = (Join-Path $PSScriptRoot 'workspace/migration-runs')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src/Workspace.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/Inventory.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/Planning.psm1') -ErrorAction Stop

try {
    if (-not $Mode) {
        Write-Host 'DMS XProtect Migration Manager | Fase 01'
        Write-Host '1. Inventario servidor A (origen)'
        Write-Host '2. Inventario servidor B (destino)'
        Write-Host '3. Crear plan (sin ejecutar cambios)'
        Write-Host '0. Salir'
        switch (Read-Host 'Seleccione una opcion') {
            '1' { $Mode = 'Inventory'; $Role = 'Origin' }
            '2' { $Mode = 'Inventory'; $Role = 'Destination' }
            '3' { $Mode = 'Plan' }
            '0' { return }
            default { throw 'Opcion invalida.' }
        }
    }

    if ($Mode -eq 'Inventory') {
        if ($Role -notin @('Origin','Destination')) { throw 'Especifique -Role Origin o Destination.' }
        $report = Get-MigrationInventory -Role $Role
        $folder = New-MigrationWorkspace -Root $Workspace
        $output = Join-Path $folder ('inventory-{0}.json' -f $Role.ToLowerInvariant())
    }
    else {
        if (-not $Operation) {
            Write-Host '1. Migrar misma version | 2. Migrar y actualizar | 3. Intercambiar roles | 4. Intercambiar y actualizar'
            $Operation = switch (Read-Host 'Operacion') {
                '1' { 'Migrate' }
                '2' { 'MigrateAndUpgrade' }
                '3' { 'Swap' }
                '4' { 'SwapAndUpgrade' }
                default { throw 'Operacion invalida.' }
            }
        }
        if (-not $OriginProfile) { $OriginProfile = Read-Host 'Ruta del perfil origen' }
        if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Ruta del perfil destino' }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'Ruta del instalador original' }
        $origin = Read-MigrationProfile -Path $OriginProfile -Role Origin
        $destination = Read-MigrationProfile -Path $DestinationProfile -Role Destination
        $source = Get-InstallerEvidence -Path $SourceInstaller
        $target = $null
        if ($Operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
            if (-not $TargetInstaller) { $TargetInstaller = Read-Host 'Ruta del instalador nuevo' }
            $target = Get-InstallerEvidence -Path $TargetInstaller
        }
        $report = New-MigrationPlan -Origin $origin -Destination $destination -Operation $Operation -SourceInstaller $source -TargetInstaller $target
        $folder = New-MigrationWorkspace -Root $Workspace
        $output = Join-Path $folder 'migration-plan.json'
    }

    Write-MigrationJson -Path $output -Data $report
    Write-Host "Resultado: $output"
    Write-Host "Estado: $($report.status)"
    if ($Mode -eq 'Plan') {
        Write-Host 'El plan no autoriza ni ejecuta cambios.'
        $report.blockers | ForEach-Object { Write-Host "- $_" }
    }
}
catch {
    Write-Error -ErrorRecord $_
    exit 1
}
