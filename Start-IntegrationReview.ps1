# Correlate existing lab observations. No installer, SQL restore, network
# task submission, service control or production execution is invoked here.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$LabFolder,[Parameter(Mandatory)][string]$FunctionalResults,
    [Parameter(Mandatory)][string]$FunctionalEvidenceFolder,[Parameter(Mandatory)][string]$JournalFolder,
    [Parameter(Mandatory)][string]$PlanHash,[Parameter(Mandatory)][string]$CurrentProfile,
    [Parameter(Mandatory)][string]$HistoryResults,[Parameter(Mandatory)][string]$HistoryEvidenceFolder,
    [Parameter(Mandatory)][string]$OutputRoot
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach ($module in @('Workspace','BackupPackage','LabCoordinator','FunctionalEvidence','RecorderMoveSequence')) {
    Import-Module (Join-Path $PSScriptRoot "src/$module.psm1") -ErrorAction Stop
}
function Read-ReviewInput([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $file=Get-Item -LiteralPath $local -Force
    if ($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 32MB) { throw 'Invalid local review JSON.' }
    $bytes=[IO.File]::ReadAllBytes($local)
    if ($bytes.Length -gt 32MB) { throw 'Review JSON too large.' }
    $algorithm=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($algorithm.ComputeHash($bytes)).Replace('-','') }
    finally { $algorithm.Dispose() }
    [pscustomobject]@{ bytes=$bytes; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
$root=Assert-PackageLocalPath -Path $OutputRoot
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected output required.' }
$management=Get-LabFunctionalBasis -Folder $LabFolder
$template=New-LabFunctionalTemplate -Basis $management
$functional=Read-ReviewInput $FunctionalResults
$functionalAssessment=Test-LabFunctionalEvidence -Template $template -Results $functional.data -EvidenceFolder $FunctionalEvidenceFolder
$runner=Join-Path $PSScriptRoot 'Start-RecorderTransition.ps1'
$context=@{ JournalFolder=$JournalFolder; PlanHash=$PlanHash }
$transition=& $runner -Mode IntegrationBasis @context
$comparison=Compare-IntegratedMigrationBasis -Management $management -Transition $transition
$history=$null
if ($transition.status -eq 'all-batches-reviewed-no-retirement' -and $comparison.issues.Count -eq 0) {
    $history=& $runner -Mode HistoryAssess @context -Profile $CurrentProfile -ResultsFile $HistoryResults -EvidenceFolder $HistoryEvidenceFolder -Confirmation 'REGISTRAR MUESTREO HISTORICO'
}
# Detect changed reviewed bases while assembling the dossier. Does not hold both
# journals locked simultaneously and is not an atomic production snapshot.
$afterManagement=Get-LabFunctionalBasis -Folder $LabFolder
$afterTransition=& $runner -Mode IntegrationBasis @context
foreach ($key in @('configSha256','validationSha256','manifestSha256')) { if ($management.$key -ne $afterManagement.$key) { throw 'Management evidence changed.' } }
foreach ($key in @('planSha256','baselineSha256','lastResultSha256','status','preHistoryRegistered')) { if ($transition.$key -ne $afterTransition.$key) { throw 'Transition evidence changed.' } }
$null=Test-LabFunctionalEvidence -Template $template -Results $functional.data -EvidenceFolder $FunctionalEvidenceFolder
$blockers=New-Object 'System.Collections.Generic.List[string]'
if ($comparison.issues.Count) { $blockers.Add('Cross-stage identity differences.') }
if ($functionalAssessment.counts.failed -or $functionalAssessment.counts.pending) { $blockers.Add('Management functional checks incomplete.') }
if ($transition.status -ne 'all-batches-reviewed-no-retirement') { $blockers.Add('Recorder batches incomplete or blocked.') }
if (-not $history) { $blockers.Add('History assessment not performed in this review.') }
elseif ($history.historyAssessment.assessment.counts.failed -or $history.historyAssessment.assessment.counts.pending -or -not $history.historyAssessment.sampleComparison.baselineAvailable) { $blockers.Add('Historical samples incomplete or pre-move reference absent.') }
$report=[pscustomobject]@{
    schemaVersion=1; mode='IntegratedLabEvidenceReviewOnly'; createdAtUtc=[DateTime]::UtcNow.ToString('o')
    status=if ($blockers.Count) { 'integrated-evidence-incomplete-stop' } else { 'integrated-evidence-reported-review-required' }
    management=$management; functionalResultsSha256=$functional.sha256; functionalAssessment=$functionalAssessment
    transition=$transition; comparison=$comparison
    historyReportPath=if ($history) { $history.path } else { $null }
    historyReportSha256=if ($history) { $history.sha256 } else { $null }
    blockers=@($blockers.ToArray())
    outstandingRealValidation=@('Exact installed release and edition, supported upgrade path if applicable','Authorized isolated Windows/SQL/XProtect environment and official installer','Actual cutover, task submission and recovery/rollback rehearsal','Playback, retention, evidence lock and full historical coverage review','Independent technical and customer sign-off')
    liveLabCertified=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
}
$output=New-MigrationWorkspace -Root $root
$copy=Join-Path $output 'functional-results.json'
[IO.File]::WriteAllBytes($copy,$functional.bytes)
$path=Join-Path $output 'integrated-review.json'
Write-MigrationJson -Path $path -Data $report
[pscustomobject]@{ folder=$output; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status=$report.status; blockers=$report.blockers; productionApproved=$false }
