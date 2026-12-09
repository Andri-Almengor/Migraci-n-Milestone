# Responsibility: interactive coordinator commands; no external operation execution.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'WorkflowState.psm1')

function Start-MigrationWorkflowConsole {
    [CmdletBinding()]
    param([string]$Folder,[string]$Root,[string]$PlanPath)
    if (-not $Folder) {
        Write-Host '1. Crear preparacion real | 2. Crear simulacion | 3. Abrir flujo existente'
        $choice = Read-Host 'Opcion'
        if ($choice -eq '3') { $Folder = Read-Host 'Carpeta del flujo' }
        elseif ($choice -in @('1','2')) {
            if (-not $PlanPath) { $PlanPath = Read-Host 'Ruta del migration-plan.json' }
            if (-not $Root) { $Root = Read-Host 'Carpeta local protegida existente' }
            $mode = if ($choice -eq '1') { 'Preparation' } else { 'Simulation' }
            $created = New-MigrationWorkflow -Root $Root -PlanPath $PlanPath -Mode $mode
            $Folder = $created.folder
            Write-Host "Flujo guardado: $Folder"
        }
        else { throw 'Opcion invalida.' }
    }
    while ($true) {
        $state = Get-MigrationWorkflow -Folder $Folder
        $summary = Get-MigrationWorkflowSummary -State $state
        Write-Host "Modo: $($summary.mode) | Revision: $($summary.revision) | Estado: $($summary.status)"
        $summary.steps | Format-Table id,hostRole,status,attempts,checkpoint -AutoSize | Out-Host
        Write-Host 'Este coordinador no ejecuta cambios de produccion.'
        if ($null -eq $summary.nextStep -or $summary.nextStep.status -eq 'blocked') { return }
        $step = $summary.nextStep
        Write-Host "Siguiente: $($step.title)"
        $action = switch ($step.status) {
            'pending' {
                if ((Read-Host 'I = iniciar revision/simulacion; S = guardar y salir') -eq 'I') { 'Begin' } else { 'Exit' }
            }
            'awaiting-manual' {
                switch (Read-Host 'A = registrar revision manual; F = fallo; S = guardar y salir') {
                    'A' { 'Approve' }; 'F' { 'Fail' }; default { 'Exit' }
                }
            }
            'running' {
                switch (Read-Host 'A = completar solo simulacion; R = registrar interrupcion; S = salir') {
                    'A' { 'Approve' }; 'R' { 'RecoverInterrupted' }; default { 'Exit' }
                }
            }
            'recovery-required' {
                if ((Read-Host 'R = reconciliar manualmente y volver a pendiente; S = salir') -eq 'R') { 'Reconcile' } else { 'Exit' }
            }
            default { 'Exit' }
        }
        if ($action -eq 'Exit') { return }
        $parameters = @{ Folder = $Folder; ExpectedRevision = $state.revision; StepId = $step.id; Action = $action }
        if ($state.mode -eq 'Preparation' -and $action -in @('Approve','Reconcile')) {
            Write-Host 'Revise evidencia y estado real fuera de la herramienta. No introduzca secretos.'
            $path = Read-Host 'Ruta de archivo de evidencia revisado'
            $file = Get-Item -LiteralPath $path -ErrorAction Stop
            if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Archivo de evidencia invalido.' }
            $parameters.EvidenceSha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
            if ((Read-Host 'Escriba REVISADO para registrar su atestacion, no autorizacion de produccion') -cne 'REVISADO') { return }
        }
        $null = Update-MigrationWorkflow @parameters
    }
}

Export-ModuleMember -Function Start-MigrationWorkflowConsole
