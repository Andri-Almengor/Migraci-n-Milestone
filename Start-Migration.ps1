# Entry point: read-only diagnostics and explicit, approved backup creation.
# No installation, restoration or role-change execution is available.
[CmdletBinding()]
param(
    [ValidateSet('Inventory','Plan','Backup','VerifyPackage')][string]$Mode,
    [ValidateSet('Origin','Destination')][string]$Role,
    [ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation,
    [string]$OriginProfile,
    [string]$DestinationProfile,
    [string]$SourceInstaller,
    [string]$TargetInstaller,
    [string]$ConfigurationFile,
    [string[]]$Databases,
    [string]$PackageFolder,
    [switch]$Advanced,
    [string]$SqlServer,
    [uri]$Gateway,
    [string]$Workspace = (Join-Path $PSScriptRoot 'workspace/migration-runs')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'src/Workspace.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/Inventory.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/Planning.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/AdvancedInventory.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/SqlBackup.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/BackupPackage.psm1') -ErrorAction Stop

try {
    if (-not $Mode) {
        Write-Host 'DMS XProtect Migration Manager | Fase 03'
        Write-Host '1. Inventario servidor A (origen)'
        Write-Host '2. Inventario servidor B (destino)'
        Write-Host '3. Crear plan (sin ejecutar cambios)'
        Write-Host '4. Diagnostico avanzado (origen o destino)'
        Write-Host '5. Crear respaldo SQL y paquete de migracion'
        Write-Host '6. Verificar paquete transferido (SHA-256)'
        Write-Host '0. Salir'
        switch (Read-Host 'Seleccione una opcion') {
            '1' { $Mode = 'Inventory'; $Role = 'Origin' }
            '2' { $Mode = 'Inventory'; $Role = 'Destination' }
            '3' { $Mode = 'Plan' }
            '4' {
                $Mode = 'Inventory'; $Advanced = $true
                $Role = switch (Read-Host '1. Origen | 2. Destino') {
                    '1' { 'Origin' }
                    '2' { 'Destination' }
                    default { throw 'Rol invalido.' }
                }
                $SqlServer = Read-Host 'Instancia SQL (Enter para omitir)'
                $gatewayInput = Read-Host 'URL HTTPS API Gateway (Enter para omitir)'
                if ($gatewayInput) { $Gateway = [uri]$gatewayInput }
            }
            '5' { $Mode = 'Backup' }
            '6' { $Mode = 'VerifyPackage' }
            '0' { return }
            default { throw 'Opcion invalida.' }
        }
    }

    if ($Mode -eq 'VerifyPackage') {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete' }
        Test-MigrationBackupPackage -Folder $PackageFolder | ConvertTo-Json -Depth 5
        return
    }
    if ($Mode -eq 'Backup') {
        if (-not $OriginProfile) { $OriginProfile = Read-Host 'Perfil JSON del servidor origen' }
        if (-not $SqlServer) { $SqlServer = Read-Host 'Instancia SQL real (en este equipo)' }
        $selection = Get-SqlBackupSelection -Server $SqlServer
        Write-Host "Instancia detectada: $($selection.serverName)"
        $selection.databases | Format-Table name,state,isEncrypted -AutoSize | Out-Host
        if (-not $Databases) {
            $Databases = @((Read-Host 'Nombres exactos de bases a respaldar, separados por punto y coma').Split(';') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        }
        if (-not $ConfigurationFile) {
            Write-Host 'PAUSA MANUAL: Management Client > File > Backup Configuration.'
            Write-Host 'Espere a que termine y copie el archivo .cnf al equipo SQL.'
            $ConfigurationFile = Read-Host 'Ruta del archivo CNF'
        }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) {
            $Workspace = Read-Host 'Carpeta local existente con ACL restringidas y acceso de escritura para SQL'
        }
        Write-Host "Origen SQL: $($selection.serverName)"
        Write-Host "Bases seleccionadas: $($Databases -join '; ')"
        Write-Host "Carpeta: $Workspace"
        Write-Host 'Confirme ventana, espacio suficiente, ACL, identidad de bases y pausa de cambios de configuracion.'
        Write-Host 'El respaldo consume recursos SQL y no incluye videos, certificados privados o restauracion de prueba.'
        if ((Read-Host 'Escriba RESPALDAR para autorizar') -cne 'RESPALDAR') { throw 'Respaldo cancelado.' }
        $package = New-MigrationBackupPackage -Root $Workspace -OriginProfile $OriginProfile -ConfigurationFile $ConfigurationFile -SqlServer $SqlServer -ExpectedServerName $selection.serverName -Databases $Databases
        $package | ConvertTo-Json -Depth 8
        return
    }

    if ($Mode -eq 'Inventory') {
        if ($Role -notin @('Origin','Destination')) { throw 'Especifique -Role Origin o Destination.' }
        $report = Get-MigrationInventory -Role $Role
        if ($Advanced -or $SqlServer -or $Gateway) {
            $token = $null
            try {
                if ($Gateway) { $token = Read-Host 'Token de acceso XProtect (no se guardara)' -AsSecureString }
                $report = Add-AdvancedMigrationInventory -Profile $report -SqlServer $SqlServer -Gateway $Gateway -Token $token
            }
            finally { if ($token) { $token.Dispose() } }
        }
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
