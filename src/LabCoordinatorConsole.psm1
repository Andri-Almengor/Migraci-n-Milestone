# Responsibility: explicit operator checkpoints for the same-version lab coordinator.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'LabCoordinator.psm1')

function Start-LabCoordinatorConsole {
    [CmdletBinding()]
    param([string]$Folder)
    Write-Host 'ENSAYO REAL: solo VM desechable aislada, distinta de A/B. No produccion.'
    if (-not $Folder) {
        $choice = Read-Host '1. Crear ensayo | 2. Abrir ensayo existente'
        if ($choice -eq '2') { $Folder = Read-Host 'Carpeta del coordinador' }
        elseif ($choice -eq '1') {
            $root = Read-Host 'Carpeta local protegida existente'
            $package = Read-Host 'Paquete original'
            $manifest = Read-Host 'SHA-256 confiable del manifiesto'
            $destination = Read-Host 'Perfil original B'
            $installer = Read-Host 'EXE original autorizado'
            $hash = Read-Host 'SHA-256 confiable del EXE'
            if ((Read-Host 'Confirme aislamiento y snapshot: escriba ENSAYO AISLADO') -cne 'ENSAYO AISLADO') { return }
            $Folder = New-LabCoordinator -Root $root -PackageFolder $package -ManifestHash $manifest -DestinationProfile $destination -Installer $installer -InstallerHash $hash
            Write-Host "Carpeta del coordinador: $Folder"
        }
        else { return }
    }
    while ($true) {
        $status = Get-LabCoordinatorStatus -Folder $Folder
        Write-Host "Estado: $($status.status) | Carpeta: $Folder"
        $status.steps | Format-Table id,title,status -AutoSize | Out-Host
        if ($null -eq $status.nextStep) { return }
        $step = $status.nextStep
        if ($step.status -eq 'recovery-required') {
            Write-Host 'No reejecute. Revise diarios de modulos, servicios, SQL y snapshot.'
            if ((Read-Host 'A = abandonar tras reconciliacion manual; S = salir') -ne 'A') { return }
        }
        elseif ($step.status -eq 'awaiting-review') {
            Write-Host "Informe: $($step.artifactPath)"
            Write-Host 'Revise configuracion, resultado, requisitos del siguiente paso y evidencias. No es certificacion.'
            $choice = Read-Host 'R = registrar revision; A = abandonar; S = salir'
            if ($choice -eq 'R') {
                $evidence = Read-Host 'Archivo local de evidencia de revision (sin secretos)'
                if ((Read-Host 'Escriba REVISADO') -cne 'REVISADO') { return }
                Register-LabCoordinatorReview -Folder $Folder -Step $step.id -ExpectedResultHash $step.resultSha256 -EvidenceFile $evidence
                continue
            }
            if ($choice -ne 'A') { return }
        }
        else {
            Write-Host "Siguiente: $($step.title)"
            $choice = Read-Host 'I = iniciar paso; A = abandonar; S = salir'
            if ($choice -eq 'I') {
                $parameters = @{ Folder=$Folder; Step=$step.id }
                switch ($step.id) {
                    'install' {
                        Write-Host 'Revise XML completo con endpoints/cuentas del laboratorio. Confirme licencia y snapshot.'
                        $parameters.ReviewedArguments = Read-Host 'Copia XML revisada'
                        $parameters.ArgumentsHash = Read-Host 'SHA-256 de XML revisado'
                        $parameters.License = Read-Host 'LIC autorizada de ensayo'
                    }
                    'restore' {
                        Write-Host 'REPLACE solo en Surveillance desechable. Detenga manualmente todos los servicios XProtect e IIS del laboratorio.'
                        $parameters.SqlServer = Read-Host 'Endpoint SQL LOCAL'
                        $parameters.ExpectedSqlName = Read-Host 'Nombre SQL exacto confirmado'
                        $check = Test-LabCoordinatorRestorePreflight -Folder $Folder -SqlServer $parameters.SqlServer -ExpectedSqlName $parameters.ExpectedSqlName
                        Write-Host "Preflight: $($check.path) | SHA-256: $($check.sha256)"
                        Write-Host 'Revise el informe y documente en archivo separado la vinculacion real SQL/Management, snapshot y autorizacion.'
                        $parameters.PreflightReport = $check.path
                        $parameters.PreflightHash = $check.sha256
                        $parameters.BindingEvidence = Read-Host 'Archivo de atestacion de vinculacion SQL (sin secretos)'
                        $parameters.BindingEvidenceHash = Read-Host 'SHA-256 revisado de atestacion'
                        if ((Read-Host 'Confirme REVISADO SQL LABORATORIO') -cne 'REVISADO SQL LABORATORIO') { return }
                    }
                    'validate' {
                        Write-Host 'Recupere contrasena y servicios mediante procedimiento oficial, sin conectar produccion.'
                        $parameters.AfterProfile = Read-Host 'Perfil avanzado Destination del laboratorio'
                    }
                }
                if ((Read-Host 'Confirme requisitos, aislamiento, permisos y autorizacion: escriba EJECUTAR ENSAYO') -cne 'EJECUTAR ENSAYO') { return }
                Invoke-LabCoordinatorStep @parameters -Confirm:$false | Out-Host
                continue
            }
            if ($choice -ne 'A') { return }
        }
        $recoveryEvidence = Read-Host 'Archivo de evidencia de reconciliacion/abandono'
        if ((Read-Host 'Confirme que no hay operaciones activas; escriba ABANDONAR') -cne 'ABANDONAR') { return }
        Stop-LabCoordinatorRun -Folder $Folder -EvidenceFile $recoveryEvidence
        return
    }
}
Export-ModuleMember -Function Start-LabCoordinatorConsole
