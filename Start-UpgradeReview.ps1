# Read-only comparison of snapshots from an externally reviewed upgrade.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Observe','Template','Assess')][string]$Mode,
    [Parameter(Mandatory)][string]$ReviewFile,[Parameter(Mandatory)][string]$ReviewHash,
    [Parameter(Mandatory)][string]$AfterProfile,[Parameter(Mandatory)][string]$OutputRoot,
    [string]$ResultsFile,[string]$EvidenceFolder,[string]$Confirmation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach ($module in @('Workspace','BackupPackage','UpgradeCompatibility','FunctionalEvidence')) { Import-Module (Join-Path $PSScriptRoot "src/$module.psm1") -ErrorAction Stop }
function Read-UpgradeJson([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $file=Get-Item -LiteralPath $local
    if ($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 32MB) { throw 'Invalid upgrade JSON.' }
    $bytes=[IO.File]::ReadAllBytes($local)
    if ($bytes.Length -gt 32MB) { throw 'Upgrade JSON too large.' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
    [pscustomobject]@{ bytes=$bytes; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
if ($ReviewHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Independently retained review hash required.' }
$review=Read-UpgradeJson $ReviewFile
if ($review.sha256 -ne $ReviewHash) { throw 'Upgrade review changed.' }
$baseline=Read-UpgradeJson (Join-Path (Split-Path -Parent $ReviewFile) 'upgrade-destination-profile.json')
if ($baseline.sha256 -ne $review.data.profileSha256) { throw 'Upgrade baseline changed.' }
$after=Read-UpgradeJson $AfterProfile
$observation=Get-UpgradePostObservation -Review $review.data -Before $baseline.data -After $after.data
$template=New-UpgradePostTemplate -Review $review.data -Observation $observation -ReviewHash $ReviewHash -AfterHash $after.sha256
$assessment=$null; $results=$null
if ($Mode -eq 'Assess') {
    if ($Confirmation -cne 'REGISTRAR REVISION DE ACTUALIZACION') { throw 'Explicit post-upgrade review confirmation required.' }
    $results=Read-UpgradeJson $ResultsFile
    $assessment=Test-LabFunctionalEvidence -Template $template -Results $results.data -EvidenceFolder $EvidenceFolder
}
$root=Assert-PackageLocalPath -Path $OutputRoot
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected output required.' }
$folder=New-MigrationWorkspace -Root $root
[IO.File]::WriteAllBytes((Join-Path $folder 'upgrade-review.json'),$review.bytes)
[IO.File]::WriteAllBytes((Join-Path $folder 'upgrade-before.json'),$baseline.bytes)
[IO.File]::WriteAllBytes((Join-Path $folder 'upgrade-after.json'),$after.bytes)
if ($results) { [IO.File]::WriteAllBytes((Join-Path $folder 'upgrade-operator-results.json'),$results.bytes) }
$path=Join-Path $folder 'upgrade-post-observation.json'
$report=[pscustomobject]@{
    schemaVersion=1; mode='UpgradePostReviewOnly'; reviewSha256=$review.sha256; baselineSha256=$baseline.sha256; afterSha256=$after.sha256
    resultsSha256=if ($results) { $results.sha256 } else { $null }; observation=$observation; assessment=$assessment
    status=if ($observation.status -notin @('same-build-observed-functional-review-required','target-build-observed-functional-review-required')) { 'reconciliation-required-stop' }
        elseif (-not $assessment -or $assessment.counts.failed -or $assessment.counts.pending) { 'functional-review-incomplete-stop' }
        else { 'operator-reported-review-independent-approval-required' }
    guidance='Do not retry the installer, downgrade, replace SQL or restore an older snapshot automatically. Retain original media and review vendor recovery procedure, current SQL state and logs.'
    executionAllowed=$false; upgradeApproved=$false; retirementAllowed=$false; productionApproved=$false; rollbackAllowed=$false
}
Write-MigrationJson -Path $path -Data $report
$templatePath=Join-Path $folder 'upgrade-post-template.json'
Write-MigrationJson -Path $templatePath -Data $template
[pscustomobject]@{ folder=$folder; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; templatePath=$templatePath; status=$report.status; observation=$observation; assessment=$assessment; productionApproved=$false }
