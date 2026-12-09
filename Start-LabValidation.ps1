# Read-only lab review tool. Writes new reports only, never changes coordinator.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Export','Assess')][string]$Mode,
    [Parameter(Mandatory)][string]$LabFolder,
    [Parameter(Mandatory)][string]$OutputRoot,
    [string]$ResultsFile,[string]$EvidenceFolder
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($module in @('Workspace','BackupPackage','LabCoordinator','FunctionalEvidence')) {
    Import-Module (Join-Path $PSScriptRoot "src/$module.psm1") -ErrorAction Stop
}
$basis = Get-LabFunctionalBasis -Folder $LabFolder
$template = New-LabFunctionalTemplate -Basis $basis
$root = Assert-PackageLocalPath -Path $OutputRoot
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected output root required.' }
if ($Mode -eq 'Export') {
    $folder = New-MigrationWorkspace -Root $root
    $path = Join-Path $folder 'functional-checklist.json'
    Write-MigrationJson -Path $path -Data $template
    Write-Host "Plantilla: $path"
    Write-Host 'Todos los resultados comienzan sin ejecutar. Edite una copia, no el original.'
    return
}
if (-not $ResultsFile -or -not $EvidenceFolder) { throw 'Results file and local evidence folder required.' }
$path = Assert-PackageLocalPath -Path $ResultsFile
$file = Get-Item -LiteralPath $path -Force
if ($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 32MB) { throw 'Invalid results file.' }
$before = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
$results = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $before) { throw 'Results changed during reading.' }
$report = Test-LabFunctionalEvidence -Template $template -Results $results -EvidenceFolder $EvidenceFolder
# Reopen journal and rebuild basis before recording this assessment.
$after = Get-LabFunctionalBasis -Folder $LabFolder
if ($after.configSha256 -ne $basis.configSha256 -or $after.validationSha256 -ne $basis.validationSha256 -or $after.manifestSha256 -ne $basis.manifestSha256) { throw 'Coordinator changed during assessment.' }
$report | Add-Member -NotePropertyName resultsSha256 -NotePropertyValue $before
$folder = New-MigrationWorkspace -Root $root
$output = Join-Path $folder 'functional-assessment.json'
Write-MigrationJson -Path $output -Data $report
Write-Host "Informe: $output"
Write-Host "$($report.status): $($report.counts.passed) aprobadas por operador, $($report.counts.failed) fallidas, $($report.counts.pending) pendientes."
Write-Host 'No autoriza produccion, actualizacion ni retiro de grabadores.'
