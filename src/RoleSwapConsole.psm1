# Responsibility: select explicit recorder identities and create role swap reports.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1')
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')

function Start-RoleSwapConsole {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Workspace,[string]$OriginProfile,[string]$DestinationProfile,[string]$AfterProfile)
    if (-not $OriginProfile) { $OriginProfile = Read-Host 'Perfil avanzado de A antes del cambio' }
    if (-not $DestinationProfile) { $DestinationProfile = Read-Host 'Perfil de B antes del cambio' }
    $origin = Read-MigrationProfile -Path $OriginProfile -Role Origin
    $destination = Read-MigrationProfile -Path $DestinationProfile -Role Destination
    $before = Get-RoleSwapTopology -Profile $origin
    $before.recorders.Values | ForEach-Object {
        [pscustomobject]@{ id = $_.recorder.id; name = if ($_.recorder.PSObject.Properties['name']) { $_.recorder.name } else { $null }; hardware = $_.hardwareCount }
    } | Format-Table -AutoSize | Out-Host
    $old = [guid](Read-Host 'GUID del grabador B, confirmado en Management Client')
    if (-not $AfterProfile) { $AfterProfile = Read-Host 'Perfil avanzado de B despues del traslado (Enter si aun no existe)' }
    $after = $null
    if ($AfterProfile) {
        $after = Read-MigrationProfile -Path $AfterProfile -Role Destination
        (Get-RoleSwapTopology -Profile $after).recorders.Values | ForEach-Object {
            [pscustomobject]@{ id = $_.recorder.id; name = if ($_.recorder.PSObject.Properties['name']) { $_.recorder.name } else { $null }; hardware = $_.hardwareCount }
        } | Format-Table -AutoSize | Out-Host
    }
    $newInput = Read-Host 'GUID del nuevo grabador A (Enter si aun no existe)'
    $new = if ($newInput) { [guid]$newInput } else { [guid]::Empty }
    Write-Host '1. Mantener grabador B para historico | 2. Exportacion verificada | 3. Retencion vencida | 4. Sin decidir'
    $strategy = switch (Read-Host 'Estrategia propuesta, no autorizacion') {
        '1' { 'KeepOldRecorder' }; '2' { 'VerifiedExport' }; '3' { 'RetentionExpired' }; '4' { 'Undecided' }
        default { throw 'Opcion invalida.' }
    }
    $report = New-RoleSwapAssessment -Origin $origin -Destination $destination -OldRecorderId $old -NewRecorderId $new -AfterProfile $after -HistoryStrategy $strategy
    $folder = New-MigrationWorkspace -Root $Workspace
    $output = Join-Path $folder 'role-swap-assessment.json'
    Write-MigrationJson -Path $output -Data $report
    # CSV is an operator worksheet, not executable instructions or proof.
    if ($report.cameraChecks.Count -gt 0) {
        $report.cameraChecks | Select-Object cameraId,hardwareId,baselineEnabled,baselineRecordingEnabled,expectedRecorderId,observedRecorderId,liveVideo,newRecordingPlayback,preMovePlayback,evidenceLocks,evidenceReference |
            Export-Csv -LiteralPath (Join-Path $folder 'camera-validation.csv') -NoTypeInformation -Encoding UTF8 -NoClobber
    }
    Write-Host "Resultado: $output"
    Write-Host "Hardware: $($report.hardwareToMove.Count) | Cameras: $($report.cameraChecks.Count)"
    Write-Host "Comparacion: $($report.topologyComparison) | Retiro B bloqueado"
    $report.blockers | ForEach-Object { Write-Host "- $_" }
}
Export-ModuleMember -Function Start-RoleSwapConsole
