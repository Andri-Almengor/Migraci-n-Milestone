# Responsibility: execute only named desktop operations in a worker runspace.
# No arbitrary command text, installer execution or production mutation.
param([string]$Root,[string]$Task,[hashtable]$InputData)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($name in @('Workspace','Inventory','AdvancedInventory','Planning','BackupPackage','DestinationPreparation','WorkflowState')) {
    Import-Module (Join-Path $Root "src/$name.psm1") -ErrorAction Stop
}
# Only fixed, localized validation messages cross the UI boundary. Never
# display raw SQL/API errors or credentials. Recheck inputs in the worker.
function Get-DesktopLocalItem {
    param([string]$Path,[ValidateSet('File','Folder')][string]$Kind,[string]$Label,[string[]]$Extensions)
    if ([string]::IsNullOrWhiteSpace($Path) -or $Path -notmatch '^[A-Za-z]:\\') { throw "DMS_INPUT: Seleccione una ruta local absoluta para $Label." }
    try {
        $local = Assert-PackageLocalPath -Path $Path
        $item = Get-Item -LiteralPath $local -Force -ErrorAction Stop
    }
    catch { throw "DMS_INPUT: Ruta no disponible o no admitida para $Label." }
    if (($Kind -eq 'Folder' -and -not $item.PSIsContainer) -or
        ($Kind -eq 'File' -and ($item.PSIsContainer -or $item.Length -lt 1))) { throw "DMS_INPUT: Seleccione un elemento valido para $Label." }
    if ($Extensions -and $item.Extension -notin $Extensions) { throw "DMS_INPUT: Extension de archivo no admitida para $Label." }
    return $local
}
$workspace = $null
if ($Task -in @('Inventory','Plan','Prepare','CreateWorkflow')) {
    $workspace = Get-DesktopLocalItem -Path $InputData.workspace -Kind Folder -Label 'la carpeta de trabajo'
}
switch ($Task) {
    'Inventory' {
        if ($InputData.role -notin @('Origin','Destination')) { throw 'DMS_INPUT: Seleccione el rol de inventario.' }
        $gateway = $null
        $token = $null
        if ($InputData.ContainsKey('token')) { $token = $InputData.token }
        if ($InputData.ContainsKey('gateway') -and $InputData.gateway) {
            Import-Module (Join-Path $Root 'src/XProtectInventory.psm1')
            try { $gateway = [uri]$InputData.gateway; $null = Get-XProtectApiBase -Gateway $gateway }
            catch { throw 'DMS_INPUT: Indique una URL HTTPS de Gateway valida, sin credenciales ni parametros.' }
            if ($token -isnot [securestring] -or $token.Length -eq 0) { throw 'DMS_INPUT: Introduzca el token para consultar el Gateway HTTPS.' }
        }
        elseif ($token -and $token.Length -gt 0) { throw 'DMS_INPUT: Indique la URL del Gateway antes de introducir el token.' }
        $report = Get-MigrationInventory -Role $InputData.role
        if ($InputData.sql -or $gateway) { $report = Add-AdvancedMigrationInventory -Profile $report -SqlServer $InputData.sql -Gateway $gateway -Token $token }
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder ('inventory-{0}.json' -f $InputData.role.ToLowerInvariant())
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = "Roles observed: $($report.detectedRoles -join ', ')" }
    }
    'Plan' {
        $origin = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.origin -Kind File -Label 'el perfil A' -Extensions @('.json')) -Role Origin
        $destination = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil B' -Extensions @('.json')) -Role Destination
        $source = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe','.msi','.iso'))
        $target = $null
        if ($InputData.operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
            $target = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.target -Kind File -Label 'el instalador objetivo' -Extensions @('.exe','.msi','.iso'))
        }
        $report = New-MigrationPlan -Origin $origin -Destination $destination -Operation $InputData.operation -SourceInstaller $source -TargetInstaller $target
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'migration-plan.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'Verify' {
        $package = Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete de migracion'
        $report = Test-MigrationBackupPackage -Folder $package
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.package); path = $null; status = $report.status; message = "Artifacts: $($report.artifactCount); actual restore not tested." }
    }
    'Prepare' {
        $package = Get-DesktopLocalItem -Path $InputData.package -Kind Folder -Label 'el paquete de migracion'
        $verified = Test-MigrationBackupPackage -Folder $package
        $origin = Read-MigrationProfile -Path (Join-Path $package 'origin-profile.json') -Role Origin
        $destination = Read-MigrationProfile -Path (Get-DesktopLocalItem -Path $InputData.destination -Kind File -Label 'el perfil B' -Extensions @('.json')) -Role Destination
        $source = Get-InstallerEvidence -Path (Get-DesktopLocalItem -Path $InputData.source -Kind File -Label 'el instalador original' -Extensions @('.exe','.msi','.iso'))
        $report = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $source -PackageVerification $verified
        $folder = New-MigrationWorkspace -Root $workspace
        $path = Join-Path $folder 'destination-preparation.json'
        Write-MigrationJson -Path $path -Data $report
        return [pscustomobject]@{ folder = $folder; path = $path; status = $report.status; message = ($report.blockers -join [Environment]::NewLine) }
    }
    'CreateWorkflow' {
        $plan = Get-DesktopLocalItem -Path $InputData.plan -Kind File -Label 'el plan de migracion' -Extensions @('.json')
        $created = New-MigrationWorkflow -Root $workspace -PlanPath $plan -Mode $InputData.mode
        $summary = Get-MigrationWorkflowSummary -State $created.state
        return [pscustomobject]@{ folder = $created.folder; path = $null; status = $summary.status; message = 'Workflow saved.'; summary = $summary }
    }
    'LoadWorkflow' {
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el flujo existente'
        $state = Get-MigrationWorkflow -Folder $folder
        $summary = Get-MigrationWorkflowSummary -State $state
        return [pscustomobject]@{ folder = (Assert-PackageLocalPath -Path $InputData.folder); path = $null; status = $summary.status; message = "Revision: $($summary.revision)"; summary = $summary }
    }
    'WorkflowAction' {
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el flujo existente'
        $current = Get-MigrationWorkflow -Folder $folder
        $summary = Get-MigrationWorkflowSummary -State $current
        if ($current.revision -ne $InputData.revision -or $current.workflowId -ne $InputData.workflowId -or
            $null -eq $summary.nextStep -or $summary.nextStep.id -ne $InputData.step) {
            throw 'DMS_INPUT: El flujo cambio. Consulte el progreso antes de registrar otra accion.'
        }
        if ($InputData.action -notin @('Begin','Approve','Fail','Reconcile','RecoverInterrupted')) { throw 'DMS_INPUT: Seleccione una accion valida.' }
        $parameters = @{ Folder=$folder; ExpectedRevision=$current.revision; StepId=$InputData.step; Action=$InputData.action }
        if ($current.mode -eq 'Preparation' -and $InputData.action -in @('Approve','Reconcile')) {
            if ($InputData.confirmation -cne 'REVISADO') { throw 'DMS_INPUT: Escriba REVISADO tras comprobar la evidencia.' }
            $evidence = Get-DesktopLocalItem -Path $InputData.evidence -Kind File -Label 'la evidencia revisada'
            $parameters.EvidenceSha256 = (Get-FileHash -LiteralPath $evidence -Algorithm SHA256).Hash
        }
        $updated = Update-MigrationWorkflow @parameters
        $summary = Get-MigrationWorkflowSummary -State $updated
        return [pscustomobject]@{ folder=$folder; path=$null; status=$summary.status; message='Accion registrada. No autoriza produccion.'; summary=$summary }
    }
    'LoadLabCoordinator' {
        Import-Module (Join-Path $Root 'src/LabCoordinator.psm1') -ErrorAction Stop
        $folder = Get-DesktopLocalItem -Path $InputData.folder -Kind Folder -Label 'el coordinador de laboratorio'
        $labSummary = Get-LabCoordinatorStatus -Folder $folder
        $message = @($labSummary.steps | ForEach-Object { "$($_.id): $($_.status)" }) -join [Environment]::NewLine
        return [pscustomobject]@{ folder=$labSummary.folder; path=$null; status=$labSummary.status; message=$message; labSummary=$labSummary }
    }
    default { throw 'Unsupported desktop task.' }
}
