# A/B observation journal. Vendor operations remain manual. Never changes
# service state, SQL, network, registration or storage.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Plan','Begin','Status','Observe','Template','Record')][string]$Mode,
    [string]$OutputRoot,[string]$JournalFolder,[string]$PlanHash,[string]$PackageFolder,[string]$ManifestHash,
    [string]$ProfileA,[string]$ProfileB,[string]$ManagementService,[string]$RecordingService,
    [guid]$OldRecorder=[guid]::Empty,[guid]$NewRecorder=[guid]::Empty,[string]$ResultsFile,[string]$EvidenceFolder,[string]$Confirmation)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach ($module in @('Workspace','BackupPackage','RoleCutover','FunctionalEvidence')) { Import-Module (Join-Path $PSScriptRoot "src/$module.psm1") -ErrorAction Stop }
function Read-Local([string]$Path) {
    $local=Assert-PackageLocalPath -Path $Path
    $item=Get-Item -LiteralPath $local
    if ($item.PSIsContainer -or $item.Length -lt 1 -or $item.Length -gt 32MB) { throw 'Invalid cutover JSON.' }
    $bytes=[IO.File]::ReadAllBytes($local)
    if ($bytes.Length -gt 32MB) { throw 'Cutover JSON too large.' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') } finally { $sha.Dispose() }
    [pscustomobject]@{ bytes=$bytes; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
function Save-Copy($Entry,[string]$Path) {
    $stream=[IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($Entry.bytes,0,$Entry.bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
}
function Read-Pair {
    $a=Read-Local $ProfileA; $b=Read-Local $ProfileB
    if ($a.data.schemaVersion -ne 1 -or $b.data.schemaVersion -ne 1) { throw 'Invalid profile schema.' }
    [pscustomobject]@{ a=$a; b=$b }
}
if ($Mode -eq 'Plan') {
    if ($Confirmation -cne 'PLANIFICAR CORTE AISLADO' -or $ManifestHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Explicit isolated planning and trusted manifest hash required.' }
    $package=Assert-PackageLocalPath -Path $PackageFolder
    $null=Test-MigrationBackupPackage -Folder $package
    $manifest=Read-Local (Join-Path $package 'manifest.json')
    if ($manifest.sha256 -ne $ManifestHash) { throw 'Manifest hash differs.' }
    $origin=Read-Local (Join-Path $package 'origin-profile.json')
    $pair=Read-Pair
    if ($pair.a.sha256 -ne $origin.sha256) { throw 'Initial A profile must match the backup package.' }
    $comparison=Compare-RoleCutoverObservation -Baseline $origin.data -A $pair.a.data -B $pair.b.data -HostB $pair.b.data.computerName -ManagementService $ManagementService -RecordingService $RecordingService -OldRecorder $OldRecorder
    if ($comparison.status -ne 'before-cutover-observed') { throw 'Initial roles not confirmed.' }
    $folder=New-MigrationWorkspace -Root (Assert-PackageLocalPath -Path $OutputRoot)
    Save-Copy $origin (Join-Path $folder 'origin.json')
    Save-Copy $pair.b (Join-Path $folder 'destination.json')
    $path=Join-Path $folder 'cutover-plan.json'
    Write-MigrationJson -Path $path -Data ([pscustomobject]@{ schemaVersion=1; mode='RoleCutoverObservationOnly'; hostA=$comparison.hostA; hostB=$comparison.hostB; siteId=$comparison.siteId
        oldRecorder=$comparison.oldRecorder; managementService=$ManagementService; recordingService=$RecordingService
        packageFolder=$package; manifestSha256=$manifest.sha256; originSha256=$origin.sha256; destinationSha256=$pair.b.sha256
        productionApproved=$false; retirementAllowed=$false })
    [pscustomobject]@{ folder=$folder; planHash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status='planned-observation-only'; executionAllowed=$false }
    return
}
if ($PlanHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Trusted original plan hash required.' }
$folder=Assert-PackageLocalPath -Path $JournalFolder
$lock=[IO.File]::Open((Assert-PackageLocalPath -Path (Join-Path $folder 'cutover.lock')),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    $entry=Read-Local (Join-Path $folder 'cutover-plan.json')
    $p=$entry.data
    if ($entry.sha256 -ne $PlanHash -or $p.mode -ne 'RoleCutoverObservationOnly' -or $p.productionApproved -ne $false -or $p.retirementAllowed -ne $false) { throw 'Invalid cutover plan.' }
    $origin=Read-Local (Join-Path $folder 'origin.json')
    $destination=Read-Local (Join-Path $folder 'destination.json')
    if ($origin.sha256 -ne $p.originSha256 -or $destination.sha256 -ne $p.destinationSha256) { throw 'Baseline changed.' }
    $null=Test-MigrationBackupPackage -Folder $p.packageFolder
    if ((Read-Local (Join-Path $p.packageFolder 'manifest.json')).sha256 -ne $p.manifestSha256) { throw 'Backup changed.' }
    $intentPath=Join-Path $folder 'cutover-intent.json'; $resultPath=Join-Path $folder 'cutover-result.json'
    $intent=$null; $result=$null
    if (Test-Path -LiteralPath $intentPath) {
        $intent=Read-Local $intentPath
        if ($intent.data.planSha256 -ne $PlanHash -or $intent.data.productionApproved -ne $false -or $intent.data.capture -notmatch '\A[0-9]{8}-[0-9]{6}-[a-f0-9]{32}\z') { throw 'Invalid cutover intent.' }
        $intentCapture=Join-Path $folder $intent.data.capture
        $ia=Read-Local (Join-Path $intentCapture 'a.json'); $ib=Read-Local (Join-Path $intentCapture 'b.json')
        if ($ia.sha256 -ne $intent.data.aSha256 -or $ib.sha256 -ne $intent.data.bSha256) { throw 'Cutover intent snapshot changed.' }
        $initial=Compare-RoleCutoverObservation -Baseline $origin.data -A $ia.data -B $ib.data -HostB $p.hostB -ManagementService $p.managementService -RecordingService $p.recordingService -OldRecorder $p.oldRecorder
        if ($initial.status -ne 'before-cutover-observed') { throw 'Initial cutover snapshot inconsistent.' }
    }
    $template=New-RoleCutoverTemplate -Plan $p -PlanHash $PlanHash
    if (Test-Path -LiteralPath $resultPath) {
        $result=Read-Local $resultPath
        if (-not $intent -or $result.data.intentSha256 -ne $intent.sha256 -or $result.data.productionApproved -ne $false -or $result.data.retirementAllowed -ne $false) { throw 'Invalid cutover result.' }
        if ($result.data.capture -notmatch '\A[0-9]{8}-[0-9]{6}-[a-f0-9]{32}\z') { throw 'Invalid capture path.' }
        $capture=Join-Path $folder $result.data.capture
        $a=Read-Local (Join-Path $capture 'a.json'); $b=Read-Local (Join-Path $capture 'b.json'); $review=Read-Local (Join-Path $capture 'review.json')
        if ($a.sha256 -ne $result.data.aSha256 -or $b.sha256 -ne $result.data.bSha256 -or $review.sha256 -ne $result.data.reviewSha256) { throw 'Cutover result snapshot changed.' }
        $comparison=Compare-RoleCutoverObservation -Baseline $origin.data -A $a.data -B $b.data -HostB $p.hostB -ManagementService $p.managementService -RecordingService $p.recordingService -OldRecorder $p.oldRecorder -NewRecorder $result.data.newRecorder
        $assessment=Test-LabFunctionalEvidence -Template $template -Results $review.data -EvidenceFolder $result.data.evidenceFolder
        $expected=if ($comparison.status -eq 'roles-observed-hardware-not-moved-review-required' -and $assessment.counts.failed -eq 0 -and $assessment.counts.pending -eq 0) { 'cutover-reported-review-required' } else { 'cutover-blocked-recovery-required' }
        if ($result.data.status -ne $expected) { throw 'Cutover result inconsistent.' }
    }
    $state=if ($result) { $result.data.status } elseif ($intent) { 'cutover-open-reconcile-before-action' } else { 'pending' }
    if ($Mode -eq 'Status') { [pscustomobject]@{ status=$state; folder=$folder; hostA=$p.hostA; hostB=$p.hostB; oldRecorder=$p.oldRecorder; newRecorder=if ($result) { $result.data.newRecorder } else { $null }; comparison=if ($result) { $comparison } else { $null }; executionAllowed=$false; retirementAllowed=$false }; return }
    if ($Mode -eq 'Template') {
        if (-not $intent -or $result) { throw 'Open cutover required.' }
        $output=New-MigrationWorkspace -Root $folder
        $path=Join-Path $output 'cutover-review-template.json'
        Write-MigrationJson -Path $path -Data $template
        [pscustomobject]@{ status='cutover-template-ready'; path=$path; executionAllowed=$false }; return
    }
    $pair=Read-Pair
    $observeParameters=@{ Baseline=$origin.data; A=$pair.a.data; B=$pair.b.data; HostB=$p.hostB; ManagementService=$p.managementService; RecordingService=$p.recordingService; OldRecorder=$p.oldRecorder }
    if ($Mode -ne 'Begin' -and $NewRecorder -ne [guid]::Empty) { $observeParameters.NewRecorder=$NewRecorder }
    $comparison=Compare-RoleCutoverObservation @observeParameters
    if ($Mode -eq 'Begin') {
        if ($state -ne 'pending' -or $Confirmation -cne 'REGISTRAR CORTE AISLADO' -or $comparison.status -ne 'before-cutover-observed') { throw 'Only initial observed roles and explicit intent allowed. No repeat.' }
        $output=New-MigrationWorkspace -Root $folder
        Save-Copy $pair.a (Join-Path $output 'a.json'); Save-Copy $pair.b (Join-Path $output 'b.json')
        Write-MigrationJson -Path $intentPath -Data ([pscustomobject]@{ planSha256=$PlanHash; capture=[IO.Path]::GetFileName($output); aSha256=$pair.a.sha256; bSha256=$pair.b.sha256; atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false })
        [pscustomobject]@{ status='cutover-open-reconcile-before-action'; executionAllowed=$false }; return
    }
    if ($Mode -eq 'Record' -and (-not $intent -or $result -or $Confirmation -cne 'REGISTRAR RESULTADO DE CORTE' -or $NewRecorder -eq [guid]::Empty)) { throw 'Open cutover, new recorder and explicit review required.' }
    $output=New-MigrationWorkspace -Root $folder
    Save-Copy $pair.a (Join-Path $output 'a.json'); Save-Copy $pair.b (Join-Path $output 'b.json')
    if ($Mode -eq 'Observe') {
        $path=Join-Path $output 'cutover-observation.json'
        Write-MigrationJson -Path $path -Data ([pscustomobject]@{ planSha256=$PlanHash; journalState=$state; aSha256=$pair.a.sha256; bSha256=$pair.b.sha256; comparison=$comparison; executionAllowed=$false })
        [pscustomobject]@{ status=$comparison.status; path=$path; comparison=$comparison; executionAllowed=$false }; return
    }
    $review=Read-Local $ResultsFile
    $assessment=Test-LabFunctionalEvidence -Template $template -Results $review.data -EvidenceFolder $EvidenceFolder
    Save-Copy $review (Join-Path $output 'review.json')
    $status=if ($comparison.status -eq 'roles-observed-hardware-not-moved-review-required' -and $assessment.counts.failed -eq 0 -and $assessment.counts.pending -eq 0) { 'cutover-reported-review-required' } else { 'cutover-blocked-recovery-required' }
    Write-MigrationJson -Path $resultPath -Data ([pscustomobject]@{ status=$status; intentSha256=$intent.sha256; capture=[IO.Path]::GetFileName($output); newRecorder=$NewRecorder.ToString()
        aSha256=$pair.a.sha256; bSha256=$pair.b.sha256; reviewSha256=$review.sha256; evidenceFolder=(Assert-PackageLocalPath -Path $EvidenceFolder)
        comparison=$comparison; assessment=$assessment; productionApproved=$false; retirementAllowed=$false })
    [pscustomobject]@{ status=$status; path=$resultPath; executionAllowed=$false; retirementAllowed=$false }
} finally { $lock.Dispose() }
