# Entry point: read-only diagnostics and explicit, approved backup creation.
# No production installation, restoration or role-change execution is available.
[CmdletBinding()]
param(
    [ValidateSet('Inventory','Plan','Backup','VerifyPackage','PrepareDestination','LabRestore','Workflow','UpgradeAssessment','RoleSwapAssessment','IntegratedPreparation','InstallerDiscovery','ReviewInstallerArguments','LabInstallation','ObserveLabInstallation','ManagementRestoreLab','ManagementValidation')][string]$Mode,
    [ValidateSet('Origin','Destination')][string]$Role,
    [ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation,
    [string]$OriginProfile,
    [string]$DestinationProfile,
    [string]$AfterProfile,
    [string]$SourceInstaller,
    [string]$TargetInstaller,
    [string]$ConfigurationFile,
    [string[]]$Databases,
    [string]$PackageFolder,
    [string]$WorkflowFolder,
    [string]$PlanPath,
    [string]$ExpectedManifestHash,
    [string]$LabReport,
    [string]$ExpectedInstallerHash,
    [string]$DiscoveryFolder,
    [string]$ReviewedArguments,
    [string]$ExpectedArgumentsHash,
    [string]$License,
    [string]$InstallRunFolder,
    [string]$ExpectedSqlName,
    [string]$ManagementRestoreReport,
    [ValidateSet('ManagementServer','RecordingServer')][string]$ExpectedRole,
    [string]$OriginHost,
    [string]$DestinationHost,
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

Import-Module (Join-Path $PSScriptRoot 'src/DestinationPreparation.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/SqlRestoreLab.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/WorkflowConsole.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/UpgradeConsole.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/RoleSwapConsole.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/Integration.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/InstallerDiscovery.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/InstallerConfiguration.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/InstallerLab.psm1') -ErrorAction Stop

Import-Module (Join-Path $PSScriptRoot 'src/ManagementRestoreLab.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'src/ManagementValidation.psm1') -ErrorAction Stop

try {
    if (-not $Mode) {
        Write-Host 'DMS XProtect Migration Manager | Fase 09C'
        Write-Host '1. Inventario servidor A (origen)'
        Write-Host '2. Inventario servidor B (destino)'
        Write-Host '3. Crear plan (sin ejecutar cambios)'
        Write-Host '4. Diagnostico avanzado (origen o destino)'
        Write-Host '5. Crear respaldo SQL y paquete de migracion'
        Write-Host '6. Verificar paquete transferido (SHA-256)'
        Write-Host '7. Preparar destino e instalador original (sin instalar)'
        Write-Host '8. Restauracion SQL de ensayo (solo laboratorio separado)'
        Write-Host '9. Coordinador de migracion (preparacion o simulacion)'
        Write-Host '10. Evaluar compatibilidad de actualizacion'
        Write-Host '11. Evaluar intercambio de funciones y proteccion del historico'
        Write-Host '12. Integrar evidencias y preparar expediente'
        Write-Host '13. Obtener Arguments.xml (solo laboratorio aislado)'
        Write-Host '14. Comparar XML original y revisado (sin instalar)'
        Write-Host '15. Instalacion nueva de ensayo (solo laboratorio)'
        Write-Host '16. Observar instalacion de ensayo y reconciliar reinicio'
        Write-Host '17. Restaurar configuracion SQL en Management Server de laboratorio'
        Write-Host '18. Comparar configuracion recuperada con origen'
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
            '7' { $Mode = 'PrepareDestination' }
            '8' { $Mode = 'LabRestore' }
            '9' { $Mode = 'Workflow' }
            '10' { $Mode = 'UpgradeAssessment' }
            '11' { $Mode = 'RoleSwapAssessment' }
            '12' { $Mode = 'IntegratedPreparation' }
            '13' { $Mode = 'InstallerDiscovery' }
            '14' { $Mode = 'ReviewInstallerArguments' }
            '15' { $Mode = 'LabInstallation' }
            '16' { $Mode = 'ObserveLabInstallation' }
            '17' { $Mode = 'ManagementRestoreLab' }
            '18' { $Mode = 'ManagementValidation' }
            '0' { return }
            default { throw 'Opcion invalida.' }
        }
    }

    if ($Mode -in @('ManagementRestoreLab','ManagementValidation')) {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete original' }
        if (-not $ExpectedManifestHash) { $ExpectedManifestHash = Read-Host 'SHA-256 confiable del manifiesto original' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida existente' }
        if ($Mode -eq 'ManagementRestoreLab') {
            if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil JSON del servidor B original (no laboratorio)' }
            if (-not $InstallRunFolder) { $InstallRunFolder = Read-Host 'Carpeta de instalacion de ensayo' }
            if (-not $SqlServer) { $SqlServer = Read-Host 'Endpoint SQL LOCAL de laboratorio' }
            if (-not $ExpectedSqlName) { $ExpectedSqlName = Read-Host 'Nombre exacto de instancia SQL de laboratorio confirmado en SSMS' }
            Write-Host 'SOLO VM desechable aislada. REPLACE sustituye Surveillance del laboratorio.'
            Write-Host 'Confirme snapshot, instalacion original equivalente, SQL vinculado, licencia y espacio.'
            Write-Host 'Detenga manualmente todos los servicios XProtect e IIS del laboratorio.'
            if ((Read-Host 'Escriba RESTAURAR LABORATORIO para autorizar') -cne 'RESTAURAR LABORATORIO') { throw 'Cancelado.' }
            Invoke-ManagementRestoreLab -PackageFolder $PackageFolder -ExpectedManifestHash $ExpectedManifestHash -DestinationProfile $DestinationProfile -InstallRunFolder $InstallRunFolder -SqlServer $SqlServer -ExpectedSqlName $ExpectedSqlName -Root $Workspace -Confirm:$false | ConvertTo-Json -Depth 8
            return
        }
        if (-not $AfterProfile) { $AfterProfile = Read-Host 'Perfil avanzado posterior del Management Server de laboratorio' }
        if (-not $ManagementRestoreReport) { $ManagementRestoreReport = Read-Host 'Ruta management-restore-result.json' }
        $package = Assert-PackageLocalPath -Path $PackageFolder
        $manifestFile = Join-Path $package 'manifest.json'
        if ($ExpectedManifestHash -notmatch '^[A-Fa-f0-9]{64}
        if (-not $DiscoveryFolder) { $DiscoveryFolder = Read-Host 'Carpeta de descubrimiento del instalador' }
        if (-not $ReviewedArguments) { $ReviewedArguments = Read-Host 'Ruta del XML revisado (copia)' }
        $template = Assert-PackageLocalPath -Path (Join-Path $DiscoveryFolder 'generated/Arguments.xml')
        $reviewed = Assert-PackageLocalPath -Path $ReviewedArguments
        Compare-InstallerArgumentFiles -Template $template -Reviewed $reviewed | ConvertTo-Json -Depth 5
        Write-Host "SHA-256 XML revisado: $((Get-FileHash -LiteralPath $reviewed -Algorithm SHA256).Hash)"
        Write-Host 'La coincidencia estructural no certifica los valores ni autoriza la instalacion.'
        return
    }

    if ($Mode -eq 'LabInstallation') {
        if (-not $OriginHost) { $OriginHost = Read-Host 'Nombre Windows real de A' }
        if (-not $DestinationHost) { $DestinationHost = Read-Host 'Nombre Windows real de B' }
        if (-not $DiscoveryFolder) { $DiscoveryFolder = Read-Host 'Carpeta de descubrimiento de este laboratorio' }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'EXE oficial de Milestone' }
        if (-not $ExpectedInstallerHash) { $ExpectedInstallerHash = Read-Host 'SHA-256 confiable del EXE' }
        if (-not $ReviewedArguments) { $ReviewedArguments = Read-Host 'XML revisado' }
        if (-not $ExpectedArgumentsHash) { $ExpectedArgumentsHash = Read-Host 'SHA-256 del XML revisado' }
        if (-not $License) { $License = Read-Host 'Ruta LIC de laboratorio autorizada' }
        if (-not $ExpectedRole) {
            $ExpectedRole = switch (Read-Host '1. Management Server | 2. Recording Server') {
                '1' { 'ManagementServer' }; '2' { 'RecordingServer' }; default { throw 'Rol invalido.' }
            }
        }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida existente' }
        Write-Host 'Solo VM desechable, limpia y aislada de produccion. Confirme snapshot, licencia, XML, SQL local de ensayo y requisitos.'
        Write-Host 'El instalador puede modificar Windows y reiniciarlo. No se repetira automaticamente.'
        if ((Read-Host 'Escriba INSTALAR LABORATORIO para autorizar') -cne 'INSTALAR LABORATORIO') { throw 'Cancelado.' }
        Invoke-LabFreshInstallation -DiscoveryFolder $DiscoveryFolder -Installer $SourceInstaller -ExpectedInstallerHash $ExpectedInstallerHash -ReviewedArguments $ReviewedArguments -ExpectedArgumentsHash $ExpectedArgumentsHash -License $License -OriginHost $OriginHost -DestinationHost $DestinationHost -Root $Workspace -ExpectedRole $ExpectedRole -Confirm:$false | ConvertTo-Json -Depth 8
        return
    }

    if ($Mode -eq 'ObserveLabInstallation') {
        if (-not $InstallRunFolder) { $InstallRunFolder = Read-Host 'Carpeta del intento de instalacion de ensayo' }
        New-LabInstallationObservation -RunFolder $InstallRunFolder | ConvertTo-Json -Depth 5
        return
    }

    if ($Mode -eq 'IntegratedPreparation') {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete original' }
        if (-not $ExpectedManifestHash) { $ExpectedManifestHash = Read-Host 'SHA-256 del manifiesto recibido desde origen por canal confiable' }
        if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil JSON de B' }
        if (-not $Operation) {
            $Operation = switch (Read-Host '1. Migrar | 2. Migrar y actualizar | 3. Intercambiar | 4. Intercambiar y actualizar') {
                '1' { 'Migrate' }; '2' { 'MigrateAndUpgrade' }; '3' { 'Swap' }; '4' { 'SwapAndUpgrade' }
                default { throw 'Operacion invalida.' }
            }
        }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'Instalador original' }
        if ($Operation -in @('MigrateAndUpgrade','SwapAndUpgrade') -and -not $TargetInstaller) { $TargetInstaller = Read-Host 'Instalador objetivo' }
        if (-not $LabReport) { $LabReport = Read-Host 'Informe SQL de laboratorio (Enter si no existe)' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida existente' }
        $result = New-IntegratedPreparation -PackageFolder $PackageFolder -ExpectedManifestHash $ExpectedManifestHash -DestinationProfile $DestinationProfile -SourceInstaller $SourceInstaller -TargetInstaller $TargetInstaller -LabReport $LabReport -Operation $Operation -Root $Workspace
        $result | ConvertTo-Json -Depth 12
        Write-Host 'Use migration-plan.json generado para iniciar el coordinador (opcion 9).'
        return
    }

    if ($Mode -eq 'InstallerDiscovery') {
        if (-not $OriginHost) { $OriginHost = Read-Host 'Nombre Windows real del servidor A' }
        if (-not $DestinationHost) { $DestinationHost = Read-Host 'Nombre Windows real del servidor B' }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'EXE oficial de Milestone' }
        if (-not $ExpectedInstallerHash) { $ExpectedInstallerHash = Read-Host 'SHA-256 del instalador verificado por canal confiable' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida de laboratorio' }
        Write-Host 'Solo laboratorio aislado. Se ejecutara el EXE con --generateargsfile; no se solicita instalacion.'
        if ((Read-Host 'Escriba DESCUBRIR si confirma origen, aislamiento y autorizacion') -cne 'DESCUBRIR') { throw 'Cancelado.' }
        Invoke-LabInstallerDiscovery -Installer $SourceInstaller -ExpectedSha256 $ExpectedInstallerHash -OriginHost $OriginHost -DestinationHost $DestinationHost -Root $Workspace -Confirm:$false | ConvertTo-Json -Depth 8
        return
    }

    if ($Mode -eq 'RoleSwapAssessment') {
        Start-RoleSwapConsole -Workspace $Workspace -OriginProfile $OriginProfile -DestinationProfile $DestinationProfile -AfterProfile $AfterProfile
        return
    }

    if ($Mode -eq 'UpgradeAssessment') {
        Start-UpgradeAssessmentConsole -Workspace $Workspace
        return
    }

    if ($Mode -eq 'Workflow') {
        $workflowRoot = if ($PSBoundParameters.ContainsKey('Workspace')) { $Workspace } else { $null }
        Start-MigrationWorkflowConsole -Folder $WorkflowFolder -Root $workflowRoot -PlanPath $PlanPath
        return
    }

    if ($Mode -in @('PrepareDestination','LabRestore')) {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete' }
        if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil JSON del servidor B' }
        $destination = Read-MigrationProfile -Path $DestinationProfile -Role Destination
        if ($Mode -eq 'PrepareDestination') {
            $verified = Test-MigrationBackupPackage -Folder $PackageFolder
            $origin = Read-MigrationProfile -Path (Join-Path $PackageFolder 'origin-profile.json') -Role Origin
            if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'Instalador de la version original' }
            $installer = Get-InstallerEvidence -Path $SourceInstaller
            $report = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verified
            $folder = New-MigrationWorkspace -Root $Workspace
            $output = Join-Path $folder 'destination-preparation.json'
            Write-MigrationJson -Path $output -Data $report
            Write-Host "Resultado: $output"
            $report.blockers | ForEach-Object { Write-Host "- $_" }
            return
        }
        if (-not $ExpectedManifestHash) { $ExpectedManifestHash = Read-Host 'SHA-256 de manifest.json recibido por canal confiable desde origen' }
        if (-not $SqlServer) { $SqlServer = Read-Host 'Instancia SQL LOCAL de laboratorio (no A ni B)' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local de laboratorio existente y protegida' }
        Write-Host 'Solo laboratorio dedicado, aislado de produccion, sin XProtect ni bases de usuario.'
        Write-Host 'Confirme procedencia del paquete, aislamiento, ACL, recursos SQL y permiso de escritura.'
        if ((Read-Host 'Escriba LABORATORIO para autorizar el ensayo') -cne 'LABORATORIO') { throw 'Ensayo cancelado.' }
        Invoke-LabRestoreRehearsal -PackageFolder $PackageFolder -ExpectedManifestHash $ExpectedManifestHash -Destination $destination -SqlServer $SqlServer -Root $Workspace -Confirm:$false | ConvertTo-Json -Depth 12
        return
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
 -or (Get-FileHash -LiteralPath $manifestFile -Algorithm SHA256).Hash -ne $ExpectedManifestHash) { throw 'Manifest hash mismatch.' }
        $null = Test-MigrationBackupPackage -Folder $package
        $manifest = Get-Content -LiteralPath $manifestFile -Raw -Encoding UTF8 | ConvertFrom-Json
        $originPath = Join-Path $package 'origin-profile.json'
        $origin = Read-MigrationProfile -Path $originPath -Role Origin
        $artifact = @($manifest.artifacts | Where-Object name -eq 'origin-profile.json')
        if ($artifact.Count -ne 1 -or (Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash -ne $artifact[0].sha256 -or (Get-FileHash -LiteralPath $manifestFile -Algorithm SHA256).Hash -ne $ExpectedManifestHash) { throw 'Package changed.' }
        $after = Read-MigrationProfile -Path (Assert-PackageLocalPath -Path $AfterProfile) -Role Destination
        $restore = Get-Content -LiteralPath (Assert-PackageLocalPath -Path $ManagementRestoreReport) -Raw -Encoding UTF8 | ConvertFrom-Json
        $report = New-ManagementValidationReport -Origin $origin -After $after -RestoreReport $restore -ExpectedManifestHash $ExpectedManifestHash
        $root = Assert-PackageLocalPath -Path $Workspace
        if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Protected existing workspace required.' }
        $folder = New-MigrationWorkspace -Root $root
        $path = Join-Path $folder 'management-validation.json'
        Write-MigrationJson -Path $path -Data $report
        Write-Host "Resultado: $path"
        Write-Host $report.status
        return
    }

    if ($Mode -eq 'ReviewInstallerArguments') {
        if (-not $DiscoveryFolder) { $DiscoveryFolder = Read-Host 'Carpeta de descubrimiento del instalador' }
        if (-not $ReviewedArguments) { $ReviewedArguments = Read-Host 'Ruta del XML revisado (copia)' }
        $template = Assert-PackageLocalPath -Path (Join-Path $DiscoveryFolder 'generated/Arguments.xml')
        $reviewed = Assert-PackageLocalPath -Path $ReviewedArguments
        Compare-InstallerArgumentFiles -Template $template -Reviewed $reviewed | ConvertTo-Json -Depth 5
        Write-Host "SHA-256 XML revisado: $((Get-FileHash -LiteralPath $reviewed -Algorithm SHA256).Hash)"
        Write-Host 'La coincidencia estructural no certifica los valores ni autoriza la instalacion.'
        return
    }

    if ($Mode -eq 'LabInstallation') {
        if (-not $OriginHost) { $OriginHost = Read-Host 'Nombre Windows real de A' }
        if (-not $DestinationHost) { $DestinationHost = Read-Host 'Nombre Windows real de B' }
        if (-not $DiscoveryFolder) { $DiscoveryFolder = Read-Host 'Carpeta de descubrimiento de este laboratorio' }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'EXE oficial de Milestone' }
        if (-not $ExpectedInstallerHash) { $ExpectedInstallerHash = Read-Host 'SHA-256 confiable del EXE' }
        if (-not $ReviewedArguments) { $ReviewedArguments = Read-Host 'XML revisado' }
        if (-not $ExpectedArgumentsHash) { $ExpectedArgumentsHash = Read-Host 'SHA-256 del XML revisado' }
        if (-not $License) { $License = Read-Host 'Ruta LIC de laboratorio autorizada' }
        if (-not $ExpectedRole) {
            $ExpectedRole = switch (Read-Host '1. Management Server | 2. Recording Server') {
                '1' { 'ManagementServer' }; '2' { 'RecordingServer' }; default { throw 'Rol invalido.' }
            }
        }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida existente' }
        Write-Host 'Solo VM desechable, limpia y aislada de produccion. Confirme snapshot, licencia, XML, SQL local de ensayo y requisitos.'
        Write-Host 'El instalador puede modificar Windows y reiniciarlo. No se repetira automaticamente.'
        if ((Read-Host 'Escriba INSTALAR LABORATORIO para autorizar') -cne 'INSTALAR LABORATORIO') { throw 'Cancelado.' }
        Invoke-LabFreshInstallation -DiscoveryFolder $DiscoveryFolder -Installer $SourceInstaller -ExpectedInstallerHash $ExpectedInstallerHash -ReviewedArguments $ReviewedArguments -ExpectedArgumentsHash $ExpectedArgumentsHash -License $License -OriginHost $OriginHost -DestinationHost $DestinationHost -Root $Workspace -ExpectedRole $ExpectedRole -Confirm:$false | ConvertTo-Json -Depth 8
        return
    }

    if ($Mode -eq 'ObserveLabInstallation') {
        if (-not $InstallRunFolder) { $InstallRunFolder = Read-Host 'Carpeta del intento de instalacion de ensayo' }
        New-LabInstallationObservation -RunFolder $InstallRunFolder | ConvertTo-Json -Depth 5
        return
    }

    if ($Mode -eq 'IntegratedPreparation') {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete original' }
        if (-not $ExpectedManifestHash) { $ExpectedManifestHash = Read-Host 'SHA-256 del manifiesto recibido desde origen por canal confiable' }
        if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil JSON de B' }
        if (-not $Operation) {
            $Operation = switch (Read-Host '1. Migrar | 2. Migrar y actualizar | 3. Intercambiar | 4. Intercambiar y actualizar') {
                '1' { 'Migrate' }; '2' { 'MigrateAndUpgrade' }; '3' { 'Swap' }; '4' { 'SwapAndUpgrade' }
                default { throw 'Operacion invalida.' }
            }
        }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'Instalador original' }
        if ($Operation -in @('MigrateAndUpgrade','SwapAndUpgrade') -and -not $TargetInstaller) { $TargetInstaller = Read-Host 'Instalador objetivo' }
        if (-not $LabReport) { $LabReport = Read-Host 'Informe SQL de laboratorio (Enter si no existe)' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida existente' }
        $result = New-IntegratedPreparation -PackageFolder $PackageFolder -ExpectedManifestHash $ExpectedManifestHash -DestinationProfile $DestinationProfile -SourceInstaller $SourceInstaller -TargetInstaller $TargetInstaller -LabReport $LabReport -Operation $Operation -Root $Workspace
        $result | ConvertTo-Json -Depth 12
        Write-Host 'Use migration-plan.json generado para iniciar el coordinador (opcion 9).'
        return
    }

    if ($Mode -eq 'InstallerDiscovery') {
        if (-not $OriginHost) { $OriginHost = Read-Host 'Nombre Windows real del servidor A' }
        if (-not $DestinationHost) { $DestinationHost = Read-Host 'Nombre Windows real del servidor B' }
        if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'EXE oficial de Milestone' }
        if (-not $ExpectedInstallerHash) { $ExpectedInstallerHash = Read-Host 'SHA-256 del instalador verificado por canal confiable' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local protegida de laboratorio' }
        Write-Host 'Solo laboratorio aislado. Se ejecutara el EXE con --generateargsfile; no se solicita instalacion.'
        if ((Read-Host 'Escriba DESCUBRIR si confirma origen, aislamiento y autorizacion') -cne 'DESCUBRIR') { throw 'Cancelado.' }
        Invoke-LabInstallerDiscovery -Installer $SourceInstaller -ExpectedSha256 $ExpectedInstallerHash -OriginHost $OriginHost -DestinationHost $DestinationHost -Root $Workspace -Confirm:$false | ConvertTo-Json -Depth 8
        return
    }

    if ($Mode -eq 'RoleSwapAssessment') {
        Start-RoleSwapConsole -Workspace $Workspace -OriginProfile $OriginProfile -DestinationProfile $DestinationProfile -AfterProfile $AfterProfile
        return
    }

    if ($Mode -eq 'UpgradeAssessment') {
        Start-UpgradeAssessmentConsole -Workspace $Workspace
        return
    }

    if ($Mode -eq 'Workflow') {
        $workflowRoot = if ($PSBoundParameters.ContainsKey('Workspace')) { $Workspace } else { $null }
        Start-MigrationWorkflowConsole -Folder $WorkflowFolder -Root $workflowRoot -PlanPath $PlanPath
        return
    }

    if ($Mode -in @('PrepareDestination','LabRestore')) {
        if (-not $PackageFolder) { $PackageFolder = Read-Host 'Carpeta del paquete' }
        if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil JSON del servidor B' }
        $destination = Read-MigrationProfile -Path $DestinationProfile -Role Destination
        if ($Mode -eq 'PrepareDestination') {
            $verified = Test-MigrationBackupPackage -Folder $PackageFolder
            $origin = Read-MigrationProfile -Path (Join-Path $PackageFolder 'origin-profile.json') -Role Origin
            if (-not $SourceInstaller) { $SourceInstaller = Read-Host 'Instalador de la version original' }
            $installer = Get-InstallerEvidence -Path $SourceInstaller
            $report = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verified
            $folder = New-MigrationWorkspace -Root $Workspace
            $output = Join-Path $folder 'destination-preparation.json'
            Write-MigrationJson -Path $output -Data $report
            Write-Host "Resultado: $output"
            $report.blockers | ForEach-Object { Write-Host "- $_" }
            return
        }
        if (-not $ExpectedManifestHash) { $ExpectedManifestHash = Read-Host 'SHA-256 de manifest.json recibido por canal confiable desde origen' }
        if (-not $SqlServer) { $SqlServer = Read-Host 'Instancia SQL LOCAL de laboratorio (no A ni B)' }
        if (-not $PSBoundParameters.ContainsKey('Workspace')) { $Workspace = Read-Host 'Carpeta local de laboratorio existente y protegida' }
        Write-Host 'Solo laboratorio dedicado, aislado de produccion, sin XProtect ni bases de usuario.'
        Write-Host 'Confirme procedencia del paquete, aislamiento, ACL, recursos SQL y permiso de escritura.'
        if ((Read-Host 'Escriba LABORATORIO para autorizar el ensayo') -cne 'LABORATORIO') { throw 'Ensayo cancelado.' }
        Invoke-LabRestoreRehearsal -PackageFolder $PackageFolder -ExpectedManifestHash $ExpectedManifestHash -Destination $destination -SqlServer $SqlServer -Root $Workspace -Confirm:$false | ConvertTo-Json -Depth 12
        return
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
