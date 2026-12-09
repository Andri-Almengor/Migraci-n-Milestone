# Laboratory acceptance dossier only. No SQL, services, installer, REST or
# network actions. Operator reports and hashes are not proof of a real test.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Plan','Template','Assess')][string]$Mode,
    [string]$OutputRoot,[string]$PlanFile,[string]$PlanHash,
    [ValidateSet('SameVersion','WithUpgrade')][string]$Scenario='SameVersion',
    [string]$HostA,[string]$HostB,[string]$SiteId,[string]$Edition,
    [string]$SourceRelease,[string]$TargetRelease,[string]$SourceBuild,[string]$TargetBuild,
    [string]$DistributionHash,[string]$ResultsFile,[string]$EvidenceFolder,[string]$Confirmation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach ($module in @('Workspace','BackupPackage','FunctionalEvidence')) {
    Import-Module (Join-Path $PSScriptRoot "src/$module.psm1") -ErrorAction Stop
}
function Read-AcceptanceJson([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $file=Get-Item -LiteralPath $local -Force
    if ($file.PSIsContainer -or $file.Length -lt 1 -or $file.Length -gt 32MB) { throw 'Invalid acceptance JSON.' }
    $bytes=[IO.File]::ReadAllBytes($local)
    if ($bytes.Length -gt 32MB) { throw 'Acceptance JSON too large.' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
    [pscustomobject]@{ bytes=$bytes; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
function Assert-AcceptancePlan($p) {
    if ($p.schemaVersion -ne 1 -or $p.mode -ne 'IsolatedLabAcceptancePlan' -or $p.productionApproved -ne $false -or $p.executionAllowed -ne $false -or $p.retirementAllowed -ne $false) { throw 'Invalid acceptance plan.' }
    if ($p.scenario -cnotin @('SameVersion','WithUpgrade') -or $p.hostA -eq $p.hostB) { throw 'Distinct lab hosts and valid scenario required.' }
    foreach ($name in @($p.hostA,$p.hostB)) { if ($name -notmatch '\A[A-Za-z0-9][A-Za-z0-9.-]{0,127}\z') { throw 'Invalid laboratory host.' } }
    $id=[guid]::Empty
    if (-not [guid]::TryParse([string]$p.siteId,[ref]$id) -or $id -eq [guid]::Empty) { throw 'Valid lab site GUID required.' }
    if ($p.edition -cnotin @('Express+','Professional+','Expert','Corporate','Essential+')) { throw 'Exact supported edition label required for review.' }
    foreach ($release in @($p.sourceRelease,$p.targetRelease)) { if ($release -notmatch '\A20[0-9]{2} R[1-3]\z') { throw 'Exact release required.' } }
    foreach ($build in @($p.sourceBuild,$p.targetBuild)) { if ($build -notmatch '\A[0-9]+(?:\.[0-9]+){1,3}\z') { throw 'Exact registered build required.' } }
    if ($p.distributionSha256 -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Trusted distribution SHA-256 required.' }
    if ($p.scenario -eq 'SameVersion' -and ($p.sourceRelease -ne $p.targetRelease -or $p.sourceBuild -ne $p.targetBuild)) { throw 'Same-version rehearsal requires identical release and build.' }
    if ($p.scenario -eq 'WithUpgrade') {
        $from=[int]($p.sourceRelease -replace ' R',''); $to=[int]($p.targetRelease -replace ' R','')
        if ($to -le $from -or $p.sourceBuild -eq $p.targetBuild) { throw 'Upgrade scenario requires a later release and distinct build; no downgrade.' }
    }
}
function New-AcceptanceTemplate($p,[string]$hash) {
    $checks=New-Object 'System.Collections.Generic.List[object]'
    function Add-Case([string]$id,[string]$subject,[string]$instruction) {
        $checks.Add([pscustomobject]@{ id=$id; subjectId=$subject; instruction=$instruction; result='not-tested'; evidenceFile=''; evidenceSha256='' })
    }
    Add-Case 'isolation' 'lab' 'Confirm authorized disposable A/B and recovery VMs, isolated VLAN, no production endpoints, test license and snapshots. Record independent approval before any action.'
    Add-Case 'distribution' 'lab' 'Verify distribution hash through trusted channel; install, launch and uninstall on clean VM. Confirm no unintended service or data changes.'
    Add-Case 'inventory' 'site' 'Compare actual inventory and GUIDs with Management Client, including disabled cameras, non-camera devices, multiple recorders and storage; record exact release/build and SQL/Windows/.NET.'
    Add-Case 'recovery-baseline' 'site' 'Capture SQL/CNF backup and verified manifest, configuration password recovery, isolated restore and DBCC CHECKDB; document all required databases and recovery limits.'
    Add-Case 'historical-before' 'site' 'Record UTC playback samples per camera, known gaps, retention, storage and Evidence Locks; retain exact sample intervals for later comparison.'
    Add-Case 'management-restore' $p.hostB 'Complete the isolated same-build management installation/restore coordinator and functional evidence; verify SQL binding, license, security, rules, events, clients and integrations.'
    Add-Case 'cutover' 'site' 'Complete the A/B cutover journal; verify exclusive management activation, registration, unique identities and recovery readiness using official tools.'
    Add-Case 'new-recorder' $p.hostA 'Register distinct empty recorder A; verify storage, Device Packs, capacity and connectivity. Keep recorder B and old media accessible.'
    Add-Case 'pilot-manual' 'site' 'Rehearse official manual Move Hardware on one separate test scenario; verify live, new recording, same historical intervals, audio/metadata and locks.'
    Add-Case 'pilot-api' 'site' 'In a separate isolated scenario verify exact version-specific REST contract; execute only authorized single hardware pilot and observe persisted task. No duplicate manual move or retry.'
    Add-Case 'interruption' 'lab' 'Rehearse interrupted intent and loss of response on disposable clone; confirm blocked resubmission, reconciliation and no duplicate task. Do not interrupt production.'
    Add-Case 'remaining-batches' 'site' 'Complete remaining authorized manual batches; compare all GUIDs and owners after each, verify disabled devices, recording and playback.'
    Add-Case 'historical-after' 'site' 'Repeat exact pre-move playback intervals per camera; review Evidence Locks and retention, verify new recordings and document gaps. Do not retire B.'
    Add-Case 'integrated-audit' 'site' 'Generate integrated-review.json with management, functional, transition and historical review; retain hash and original journals. Correlate with cutover by site/recorder IDs; explain separate lab instances.'
    Add-Case 'recovery-drill' 'lab' 'On separate disposable clone rehearse supported recovery and restore; confirm SQL state, exclusive management, recorder binding, playback and no duplicate identities. Never auto-rollback.'
    Add-Case 'timing' 'lab' 'Record UTC cutover/recovery start/end, per-camera interruption and measured recording gaps; compare actual recovery time and data loss against independently agreed RTO/RPO. Missing measurements or exceeded limits fail.'
    if ($p.scenario -eq 'WithUpgrade') {
        Add-Case 'upgrade-route' 'site' 'Verify exact edition/build and every vendor-supported hop, installer signature/hash, requirements and component order. If route unknown leave pending; do not launch.'
        Add-Case 'upgrade-checkpoint' 'site' 'Verify fresh tested backup/checkpoint before each authorized hop, preserve logs and record build/SQL state.'
        Add-Case 'upgrade-post' 'site' 'Complete post-upgrade comparison per hop, including builds, topology, storage, logs, SQL and per-camera playback. No downgrade or blind retry.'
    }
    Add-Case 'independent-review' 'lab' 'Independent technical reviewer verifies source evidence, exact release, coverage, unresolved defects, measurements and recovery. Record name, date and decision; this tool grants no production approval.'
    [pscustomobject]@{ schemaVersion=1; mode='IsolatedLabAcceptanceEvidence'; configSha256=$hash; validationSha256=$p.distributionSha256; manifestSha256=$hash
        host=$p.hostB; siteId=$p.siteId; operator=''; checks=@($checks.ToArray())
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false }
}
$root=Assert-PackageLocalPath -Path $OutputRoot
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected workspace required.' }
if ($Mode -eq 'Plan') {
    if ($Confirmation -cne 'PLANIFICAR ENSAYO AISLADO') { throw 'Explicit isolated planning confirmation required.' }
    $plan=[pscustomobject]@{ schemaVersion=1; mode='IsolatedLabAcceptancePlan'; createdAtUtc=[DateTime]::UtcNow.ToString('o')
        scenario=$Scenario; hostA=$HostA; hostB=$HostB; siteId=$SiteId; edition=$Edition
        sourceRelease=$SourceRelease; targetRelease=$TargetRelease; sourceBuild=$SourceBuild; targetBuild=$TargetBuild; distributionSha256=$DistributionHash
        productionApproved=$false; executionAllowed=$false; retirementAllowed=$false }
    Assert-AcceptancePlan $plan
    $folder=New-MigrationWorkspace -Root $root
    $path=Join-Path $folder 'lab-acceptance-plan.json'
    Write-MigrationJson -Path $path -Data $plan
    $hash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    $templatePath=Join-Path $folder 'lab-acceptance-template.json'
    Write-MigrationJson -Path $templatePath -Data (New-AcceptanceTemplate $plan $hash)
    [pscustomobject]@{ folder=$folder; path=$path; planHash=$hash; templatePath=$templatePath; status='planned-not-executed'; liveLabCertified=$false; productionApproved=$false }
    return
}
if ($PlanHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Independently retained plan SHA-256 required.' }
$entry=Read-AcceptanceJson $PlanFile
if ($entry.sha256 -ne $PlanHash) { throw 'Acceptance plan changed.' }
Assert-AcceptancePlan $entry.data
$template=New-AcceptanceTemplate $entry.data $PlanHash
$assessment=$null; $results=$null
if ($Mode -eq 'Assess') {
    if ($Confirmation -cne 'REGISTRAR ENSAYO AISLADO') { throw 'Explicit acceptance review confirmation required.' }
    $results=Read-AcceptanceJson $ResultsFile
    $assessment=Test-LabFunctionalEvidence -Template $template -Results $results.data -EvidenceFolder $EvidenceFolder
}
$folder=New-MigrationWorkspace -Root $root
[IO.File]::WriteAllBytes((Join-Path $folder 'lab-acceptance-plan.json'),$entry.bytes)
$templatePath=Join-Path $folder 'lab-acceptance-template.json'
Write-MigrationJson -Path $templatePath -Data $template
if ($Mode -eq 'Template') { [pscustomobject]@{ folder=$folder; templatePath=$templatePath; status='template-ready'; liveLabCertified=$false; productionApproved=$false }; return }
[IO.File]::WriteAllBytes((Join-Path $folder 'lab-acceptance-results.json'),$results.bytes)
$report=[pscustomobject]@{
    schemaVersion=1; mode='IsolatedLabAcceptanceReviewOnly'; createdAtUtc=[DateTime]::UtcNow.ToString('o')
    status=if ($assessment.counts.failed) { 'reported-failures-stop' } elseif ($assessment.counts.pending) { 'reported-pending-stop' } else { 'operator-reported-complete-independent-review-required' }
    planSha256=$PlanHash; resultsSha256=$results.sha256; scenario=$entry.data.scenario; assessment=$assessment
    evidenceFolder=(Assert-PackageLocalPath -Path $EvidenceFolder)
    evidenceContentVerified=$false; measuredRtoRpoVerified=$false; integratedJournalsRevalidated=$false
    liveLabCertified=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false; rollbackAllowed=$false
}
$path=Join-Path $folder 'lab-acceptance-report.json'
Write-MigrationJson -Path $path -Data $report
[pscustomobject]@{ folder=$folder; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status=$report.status; assessment=$assessment; liveLabCertified=$false; productionApproved=$false }
