# Register observations for a manual, isolated recorder transition rehearsal.
# This script cannot move hardware, change services, retire recorders or delete media.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Plan','Status','Begin','Template','Record','ProbeApi','InspectApiTask','Reconcile','HistoryTemplate','HistoryAssess','HistoryPreTemplate','HistoryPreAssess','IntegrationBasis')][string]$Mode,
    [string]$OutputRoot,[string]$JournalFolder,[string]$PlanHash,[string]$Profile,
    [guid]$SourceRecorder,[guid]$TargetRecorder,[ValidateRange(1,50)][int]$BatchSize=5,
    [string]$ResultsFile,[string]$EvidenceFolder,[string]$Confirmation,
    [uri]$Gateway,[securestring]$Token,[string]$TaskReceiptFile
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($name in @('Workspace','BackupPackage','RecorderMoveSequence','FunctionalEvidence')) {
    Import-Module (Join-Path $PSScriptRoot "src/$name.psm1") -ErrorAction Stop
}
function Read-LocalJson([string]$Path) {
    $local = Assert-PackageLocalPath -Path $Path
    $item = Get-Item -LiteralPath $local -Force
    if ($item.PSIsContainer -or $item.Length -lt 1 -or $item.Length -gt 32MB) { throw 'Invalid local JSON file.' }
    $bytes = [IO.File]::ReadAllBytes($local)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    [pscustomobject]@{ path=$local; bytes=$bytes; sha256=$hash; data=([Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF) | ConvertFrom-Json) }
}
function Read-ObservedProfile([string]$Path) {
    $entry = Read-LocalJson $Path
    if ($entry.data.schemaVersion -ne 1 -or $entry.data.operatorRole -ne 'Destination') { throw 'Expected Destination profile on new management host.' }
    return $entry
}
function Save-InputCopy($Entry,[string]$Path) {
    $stream = [IO.File]::Open($Path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.Write($Entry.bytes,0,$Entry.bytes.Length); $stream.Flush($true) }
    finally { $stream.Dispose() }
}
function Get-BatchPath([int]$Number,[string]$Kind) { Join-Path $localFolder ('batch-{0:D6}-{1}.json' -f $Number,$Kind) }
function Get-InternalJson([string]$Relative,[string]$ExpectedHash) {
    if ($Relative -notmatch '\A[A-Za-z0-9-]+/[A-Za-z0-9-]+\.json\z') { throw 'Invalid journal evidence path.' }
    $entry = Read-LocalJson (Join-Path $localFolder $Relative)
    if ($entry.sha256 -ne $ExpectedHash) { throw 'Journal snapshot hash changed.' }
    return $entry
}
if ($Mode -eq 'Plan') {
    if ($Confirmation -cne 'ENSAYO AISLADO') { throw 'Confirm isolated lab and authorization before planning.' }
    $base = Read-ObservedProfile $Profile
    $sequence = New-RecorderMoveSequence -Before $base.data -SourceRecorder $SourceRecorder -TargetRecorder $TargetRecorder -BatchSize $BatchSize
    $root = Assert-PackageLocalPath -Path $OutputRoot
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected output root required.' }
    $folder = New-MigrationWorkspace -Root $root
    Save-InputCopy $base (Join-Path $folder 'baseline.json')
    $sequence | Add-Member -NotePropertyName baselineSha256 -NotePropertyValue $base.sha256
    $planPath = Join-Path $folder 'recorder-move-plan.json'
    Write-MigrationJson -Path $planPath -Data $sequence
    [pscustomobject]@{ folder=$folder; planHash=(Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash; batches=$sequence.batches.Count; hardware=$sequence.hardwareCount; cameras=$sequence.cameraCount; status='planned-observation-only'; executionAllowed=$false }
    return
}
if ($PlanHash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Keep and provide the original plan SHA-256 from an independent record.' }
$localFolder = Assert-PackageLocalPath -Path $JournalFolder
if (-not (Test-Path -LiteralPath $localFolder -PathType Container)) { throw 'Journal directory required.' }
$lockPath = Assert-PackageLocalPath -Path (Join-Path $localFolder 'recorder-move.lock')
$lock = [IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    $planEntry = Read-LocalJson (Join-Path $localFolder 'recorder-move-plan.json')
    if ($planEntry.sha256 -ne $PlanHash) { throw 'Plan SHA-256 mismatch.' }
    $sequence = $planEntry.data
    $base = Read-ObservedProfile (Join-Path $localFolder 'baseline.json')
    if ($base.sha256 -ne $sequence.baselineSha256) { throw 'Baseline changed.' }
    $null = Test-RecorderMoveCheckpoint -Before $base.data -After $base.data -Sequence $sequence -CompletedBatches 0
    $previousHash = ''
    $reviewed = 0
    $state = 'pending'
    $next = $null
    $intent = $null
    for ($number=1; $number -le $sequence.batches.Count; $number++) {
        $intentPath = Get-BatchPath $number 'intent'
        $resultPath = Get-BatchPath $number 'result'
        $hasIntent = Test-Path -LiteralPath $intentPath
        $hasResult = Test-Path -LiteralPath $resultPath
        if ($null -ne $next) {
            if ($hasIntent -or $hasResult) { throw 'Out-of-order journal files.' }
            continue
        }
        if (-not $hasIntent) {
            if ($hasResult) { throw 'Result without intent.' }
            $next=$number; $state='pending'; continue
        }
        $intent = Read-LocalJson $intentPath
        if ($intent.data.planSha256 -ne $PlanHash -or $intent.data.batchNumber -ne $number -or
            $intent.data.previousResultSha256 -ne $previousHash -or $intent.data.productionApproved -ne $false) { throw 'Invalid intent chain.' }
        $before = Get-InternalJson $intent.data.profilePath $intent.data.profileSha256
        $check = Test-RecorderMoveCheckpoint -Before $base.data -After $before.data -Sequence $sequence -CompletedBatches ($number-1)
        if ($check.status -ne 'checkpoint-matches-review-required') { throw 'Recorded pre-move topology differs.' }
        if (-not $hasResult) { $next=$number; $state='awaiting-observation'; continue }
        $result = Read-LocalJson $resultPath
        if ($result.data.intentSha256 -ne $intent.sha256 -or $result.data.batchNumber -ne $number -or $result.data.productionApproved -ne $false -or $result.data.retirementAllowed -ne $false) { throw 'Invalid result chain.' }
        $after = Get-InternalJson $result.data.profilePath $result.data.profileSha256
        $check = Test-RecorderMoveCheckpoint -Before $base.data -After $after.data -Sequence $sequence -CompletedBatches $number
        if ($check.status -ne 'checkpoint-matches-review-required') {
            if ($result.data.status -ne 'blocked-topology') { throw 'Recorded topology result differs.' }
            $next=$number; $state='blocked-topology'; continue
        }
        $reviewTemplate = New-RecorderMoveReviewTemplate -Before $base.data -Sequence $sequence -BatchNumber $number -PlanHash $PlanHash -IntentHash $intent.sha256 -BaselineHash $base.sha256
        $review = Get-InternalJson $result.data.resultsPath $result.data.resultsSha256
        $assessment = Test-LabFunctionalEvidence -Template $reviewTemplate -Results $review.data -EvidenceFolder $result.data.evidenceFolder
        $expectedStatus = if ($assessment.status -eq 'operator-reported-checks-complete-review-required') { 'reviewed' } else { 'blocked-functional' }
        if ($result.data.status -ne $expectedStatus) { throw 'Recorded functional status differs.' }
        if ($expectedStatus -ne 'reviewed') { $next=$number; $state=$expectedStatus; continue }
        $previousHash=$result.sha256
        $reviewed++
    }
    if ($null -eq $next) { $state='all-batches-reviewed-no-retirement' }
    $preIndexPath=Assert-PackageLocalPath -Path (Join-Path $localFolder 'history-pre-reference.json')
    $preExists=Test-Path -LiteralPath $preIndexPath
    if ($Mode -eq 'IntegrationBasis') {
        Import-Module (Join-Path $PSScriptRoot 'src/RoleSwap.psm1') -ErrorAction Stop
        $topology=Get-RoleSwapTopology -Profile $base.data
        [pscustomobject]@{
            schemaVersion=1; mode='TransitionIntegrationBasis'; managementHost=$sequence.managementHost; siteId=$sequence.siteId
            planSha256=$PlanHash; baselineSha256=$base.sha256; lastResultSha256=$previousHash
            sourceRecorder=$sequence.sourceRecorder; targetRecorder=$sequence.targetRecorder
            recorders=@($topology.recorders.Keys | Sort-Object)
            hardware=@($topology.hardware.Values | Sort-Object id | Select-Object id,recorderId,enabled)
            cameras=@($topology.cameras.Values | Sort-Object id | Select-Object id,hardwareId,recorderId,enabled,recordingEnabled)
            status=$state; reviewedBatches=$reviewed; totalBatches=$sequence.batches.Count
            preHistoryRegistered=$preExists; productionApproved=$false; retirementAllowed=$false
        }
        return
    }
    if ($Mode -eq 'Status') {
        [pscustomobject]@{ folder=$localFolder; status=$state; reviewedBatches=$reviewed; totalBatches=$sequence.batches.Count; nextBatch=$next; nextHardware=if ($null -ne $next) { $sequence.batches[$next-1].hardwareIds } else { @() }; preHistoryRegistered=$preExists; productionApproved=$false; retirementAllowed=$false }
        return
    }
    if ($Mode -in @('HistoryPreTemplate','HistoryPreAssess')) {
        if ($state -ne 'pending' -or $reviewed -ne 0 -or $preExists) { throw 'Pre-move history must be registered once, before the first intent.' }
        $observed=Read-ObservedProfile $Profile
        $checkpoint=Test-RecorderMoveCheckpoint -Before $base.data -After $observed.data -Sequence $sequence -CompletedBatches 0
        if ($checkpoint.status -ne 'checkpoint-matches-review-required') { throw 'Pre-move topology differs.' }
        $template=New-RecorderPreHistoryTemplate -Before $base.data -Sequence $sequence -PlanHash $PlanHash -BaselineHash $base.sha256
        if ($Mode -eq 'HistoryPreTemplate') {
            $output=New-MigrationWorkspace -Root $localFolder
            $path=Join-Path $output 'history-pre-template.json'
            Write-MigrationJson -Path $path -Data $template
            [pscustomobject]@{ folder=$output; path=$path; status='history-pre-template-ready'; retirementAllowed=$false }
            return
        }
        if ($Confirmation -cne 'REGISTRAR HISTORICO PREVIO') { throw 'Explicit pre-move review confirmation required.' }
        $entry=Read-LocalJson $ResultsFile
        $evidence=Assert-PackageLocalPath -Path $EvidenceFolder
        $assessment=Test-LabFunctionalEvidence -Template $template -Results $entry.data -EvidenceFolder $evidence
        $output=New-MigrationWorkspace -Root $localFolder
        Save-InputCopy $observed (Join-Path $output 'history-pre-profile.json')
        Save-InputCopy $entry (Join-Path $output 'history-pre-results.json')
        $relative=[IO.Path]::GetFileName($output)
        $complete=$assessment.counts.failed -eq 0 -and $assessment.counts.pending -eq 0
        $record=[pscustomobject]@{
            schemaVersion=1; mode='RecorderPreHistoryObservation'; planSha256=$PlanHash; baselineSha256=$base.sha256
            createdAtUtc=[DateTime]::UtcNow.ToString('o'); profilePath=($relative+'/history-pre-profile.json'); profileSha256=$observed.sha256
            resultsPath=($relative+'/history-pre-results.json'); resultsSha256=$entry.sha256; evidenceFolder=$evidence; assessment=$assessment
            status=if ($complete) { 'history-pre-samples-reported-complete' } else { 'history-pre-incomplete-review-required' }
            executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
        }
        $path=Join-Path $output 'history-pre-assessment.json'
        Write-MigrationJson -Path $path -Data $record
        if ($complete) {
            Write-MigrationJson -Path $preIndexPath -Data ([pscustomobject]@{ path=($relative+'/history-pre-assessment.json'); sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash })
        }
        [pscustomobject]@{ folder=$output; path=$path; status=$record.status; historyAssessment=$record }
        return
    }
    if ($Mode -in @('HistoryTemplate','HistoryAssess')) {
        if ($state -ne 'all-batches-reviewed-no-retirement') { throw 'All batches must be reviewed before final history sampling.' }
        $observed=Read-ObservedProfile $Profile
        $checkpoint=Test-RecorderMoveCheckpoint -Before $base.data -After $observed.data -Sequence $sequence -CompletedBatches $reviewed
        if ($checkpoint.status -ne 'checkpoint-matches-review-required') { throw 'Current topology differs; reconcile before history review.' }
        $template=New-RecorderHistoryTemplate -Before $base.data -Sequence $sequence -PlanHash $PlanHash -LastResultHash $previousHash -BaselineHash $base.sha256
        if ($Mode -eq 'HistoryTemplate') {
            $output=New-MigrationWorkspace -Root $localFolder
            $path=Join-Path $output 'history-review-template.json'
            Write-MigrationJson -Path $path -Data $template
            [pscustomobject]@{ folder=$output; path=$path; status='history-template-ready'; checks=@($template.checks).Count; retirementAllowed=$false }
            return
        }
        if ($Confirmation -cne 'REGISTRAR MUESTREO HISTORICO') { throw 'Explicit history review confirmation required.' }
        $entry=Read-LocalJson $ResultsFile
        $evidence=Assert-PackageLocalPath -Path $EvidenceFolder
        $assessment=Test-LabFunctionalEvidence -Template $template -Results $entry.data -EvidenceFolder $evidence
        $preAssessment=$null
        $preReferenceHash=''
        if ($preExists) {
            $index=Read-LocalJson $preIndexPath
            $preReferenceHash=$index.sha256
            $pre=Get-InternalJson $index.data.path $index.data.sha256
            if ($pre.data.mode -ne 'RecorderPreHistoryObservation' -or $pre.data.planSha256 -ne $PlanHash -or $pre.data.baselineSha256 -ne $base.sha256 -or $pre.data.status -ne 'history-pre-samples-reported-complete' -or $pre.data.retirementAllowed -ne $false) { throw 'Invalid pre-history reference.' }
            $preProfile=Get-InternalJson $pre.data.profilePath $pre.data.profileSha256
            $preCheckpoint=Test-RecorderMoveCheckpoint -Before $base.data -After $preProfile.data -Sequence $sequence -CompletedBatches 0
            if ($preCheckpoint.status -ne 'checkpoint-matches-review-required') { throw 'Invalid pre-history topology.' }
            $preResults=Get-InternalJson $pre.data.resultsPath $pre.data.resultsSha256
            $preTemplate=New-RecorderPreHistoryTemplate -Before $base.data -Sequence $sequence -PlanHash $PlanHash -BaselineHash $base.sha256
            $preAssessment=Test-LabFunctionalEvidence -Template $preTemplate -Results $preResults.data -EvidenceFolder $pre.data.evidenceFolder
            if ($preAssessment.counts.failed -or $preAssessment.counts.pending) { throw 'Pre-history evidence incomplete.' }
        }
        $historyComparison=Get-RecorderHistoryEvidenceComparison -PreAssessment $preAssessment -PostAssessment $assessment
        $output=New-MigrationWorkspace -Root $localFolder
        Save-InputCopy $observed (Join-Path $output 'history-current-profile.json')
        Save-InputCopy $entry (Join-Path $output 'history-operator-results.json')
        $status=if ($assessment.counts.failed -gt 0) { 'history-sample-failures-stop' }
            elseif ($assessment.counts.pending -gt 0) { 'history-samples-pending' }
            else { 'history-samples-reported-complete-independent-review-required' }
        $report=[pscustomobject]@{
            schemaVersion=1; mode='RecorderHistorySamplingOnly'; status=$status; createdAtUtc=[DateTime]::UtcNow.ToString('o')
            siteId=$sequence.siteId; managementHost=$sequence.managementHost; sourceRecorder=$sequence.sourceRecorder; targetRecorder=$sequence.targetRecorder
            planSha256=$PlanHash; lastResultSha256=$previousHash; baselineSha256=$base.sha256; currentProfileSha256=$observed.sha256
            resultsSha256=$entry.sha256; evidenceFolder=$evidence; assessment=$assessment; comparison=$checkpoint
            preHistoryReferenceSha256=$preReferenceHash; sampleComparison=$historyComparison
            strategy='KeepOldRecorder'; fullHistoricalCoverageVerified=$false; evidenceContentVerified=$false
            executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
        }
        $path=Join-Path $output 'history-assessment.json'
        Write-MigrationJson -Path $path -Data $report
        [pscustomobject]@{ folder=$output; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status=$status; historyAssessment=$report }
        return
    }
    if ($Mode -eq 'Reconcile') {
        $observed=Read-ObservedProfile $Profile
        $report=Get-RecorderMoveReconciliation -Before $base.data -Observed $observed.data -Sequence $sequence -ReviewedBatches $reviewed -JournalState $state
        $output=New-MigrationWorkspace -Root $localFolder
        $capturePath=Join-Path $output 'reconciliation-profile.json'
        Save-InputCopy $observed $capturePath
        $report | Add-Member -NotePropertyName planSha256 -NotePropertyValue $PlanHash
        $report | Add-Member -NotePropertyName baselineSha256 -NotePropertyValue $base.sha256
        $report | Add-Member -NotePropertyName previousResultSha256 -NotePropertyValue $previousHash
        $report | Add-Member -NotePropertyName intentSha256 -NotePropertyValue $(if ($state -in @('awaiting-observation','blocked-topology','blocked-functional')) { $intent.sha256 } else { '' })
        $report | Add-Member -NotePropertyName observedProfileSha256 -NotePropertyValue $observed.sha256
        $report | Add-Member -NotePropertyName createdAtUtc -NotePropertyValue ([DateTime]::UtcNow.ToString('o'))
        $path=Join-Path $output 'reconciliation-report.json'
        Write-MigrationJson -Path $path -Data $report
        [pscustomobject]@{ folder=$output; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; status=$report.status; reconciliation=$report }
        return
    }
    if ($Mode -eq 'InspectApiTask') {
        if ($state -ne 'awaiting-observation' -or @($sequence.batches[$next-1].hardwareIds).Count -ne 1 -or $Confirmation -cne 'CONSULTAR TAREA DE ENSAYO') { throw 'Open single-hardware lab batch and explicit confirmation required.' }
        if (-not $Gateway -or $env:COMPUTERNAME -ine $sequence.managementHost) { throw 'Run only on the observed lab management host.' }
        Import-Module (Join-Path $PSScriptRoot 'src/XProtectInventory.psm1') -ErrorAction Stop
        $gatewayBase=Get-XProtectApiBase -Gateway $Gateway
        $probes=@($base.data.advancedProbes | Where-Object { $_.name -eq 'xprotectConfiguration' -and $_.status -eq 'observed' })
        if ($probes.Count -ne 1 -or -not $probes[0].data.PSObject.Properties['gateway'] -or $gatewayBase -cne $probes[0].data.gateway) { throw 'Gateway must match baseline.' }
        $entry=Read-LocalJson $TaskReceiptFile
        $receipt=ConvertFrom-XProtectMoveReceipt -Response $entry.data
        $ownedToken=$false
        if (-not $Token) { $Token=Read-Host 'Token temporal del Gateway de laboratorio' -AsSecureString; $ownedToken=$true }
        try {
            $task=Get-XProtectMoveTaskObservation -Gateway $Gateway -Token $Token -TaskId $receipt.taskId -SiteId $sequence.siteId
            $output=New-MigrationWorkspace -Root $localFolder
            $path=Join-Path $output 'api-task-observation.json'
            Write-MigrationJson -Path $path -Data ([pscustomobject]@{
                schemaVersion=1; mode='OperatorSuppliedTaskReceiptObservationOnly'; planSha256=$PlanHash; intentSha256=$intent.sha256
                batchNumber=$next; expectedHardware=$sequence.batches[$next-1].hardwareIds[0]; receiptSha256=$entry.sha256
                createdAtUtc=[DateTime]::UtcNow.ToString('o'); observation=$task
                taskHardwareAssociationVerified=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
            })
            [pscustomobject]@{ status=$task.status; taskId=$task.taskId; progress=$task.progress; path=$path; taskHardwareAssociationVerified=$false; executionAllowed=$false; retirementAllowed=$false }
            return
        }
        finally { if ($ownedToken -and $Token) { $Token.Dispose() } }
    }
    if ($Mode -eq 'ProbeApi') {
        if ($state -ne 'pending' -or $Confirmation -cne 'CONSULTAR API DE ENSAYO') { throw 'Pending batch and explicit lab confirmation required.' }
        if (-not $Gateway -or $env:COMPUTERNAME -ine $sequence.managementHost) { throw 'Run only on the observed new management lab host B.' }
        Import-Module (Join-Path $PSScriptRoot 'src/XProtectInventory.psm1') -ErrorAction Stop
        $gatewayBase = Get-XProtectApiBase -Gateway $Gateway
        $probes = @($base.data.advancedProbes | Where-Object { $_.name -eq 'xprotectConfiguration' -and $_.status -eq 'observed' })
        if ($probes.Count -ne 1 -or -not $probes[0].data.PSObject.Properties['gateway'] -or $gatewayBase -cne $probes[0].data.gateway) { throw 'Gateway must match the original observed baseline.' }
        $ownedToken = $false
        if (-not $Token) { $Token = Read-Host 'Token temporal del Gateway de laboratorio' -AsSecureString; $ownedToken = $true }
        try {
            try { $live = Get-XProtectConfigurationInventory -Gateway $Gateway -Token $Token }
            catch { throw 'Live Configuration API inventory failed. No action submitted.' }
            $observed = [pscustomobject]@{ operatorRole='Destination'; computerName=$env:COMPUTERNAME; advancedProbes=@([pscustomobject]@{ name='xprotectConfiguration'; status='observed'; data=$live }) }
            $comparison = Test-RecorderMoveCheckpoint -Before $base.data -After $observed -Sequence $sequence -CompletedBatches ($next-1)
            if ($comparison.status -ne 'checkpoint-matches-review-required') { throw 'Live topology differs; do not move hardware.' }
            $checks = @(foreach ($id in $sequence.batches[$next-1].hardwareIds) {
                Get-XProtectMoveCapability -Gateway $Gateway -Token $Token -HardwareId $id -SourceRecorder $sequence.sourceRecorder -TargetRecorder $sequence.targetRecorder
            })
            $missing = @($checks | Where-Object { -not $_.taskAdvertised }).Count
            $report = [pscustomobject]@{
                schemaVersion=1; mode='RecorderMoveApiDiscoveryOnly'; createdAtUtc=[DateTime]::UtcNow.ToString('o')
                planSha256=$PlanHash; baselineSha256=$base.sha256; previousResultSha256=$previousHash; batchNumber=$next
                siteId=$sequence.siteId; managementHost=$sequence.managementHost; gateway=$gatewayBase
                status=if ($missing) { 'task-not-advertised-blocked' } else { 'task-advertised-contract-review-required' }
                comparison=$comparison; checks=$checks; parameterSchemaVerified=$false; executionAllowed=$false
                productionApproved=$false; retirementAllowed=$false
            }
            $output = New-MigrationWorkspace -Root $localFolder
            $path = Join-Path $output 'move-api-discovery.json'
            Write-MigrationJson -Path $path -Data $report
            [pscustomobject]@{ status=$report.status; batchNumber=$next; path=$path; sha256=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash; executionAllowed=$false; retirementAllowed=$false }
            return
        }
        finally { if ($ownedToken -and $Token) { $Token.Dispose() } }
    }
    if ($Mode -eq 'Begin') {
        if ($state -ne 'pending' -or $Confirmation -cne 'REGISTRAR LOTE DE ENSAYO') { throw 'Pending batch and explicit isolated-lab confirmation required. No retry.' }
        $before = Read-ObservedProfile $Profile
        $check = Test-RecorderMoveCheckpoint -Before $base.data -After $before.data -Sequence $sequence -CompletedBatches ($next-1)
        if ($check.status -ne 'checkpoint-matches-review-required') { throw 'Pre-move topology differs; stop and reconcile.' }
        $capture = New-MigrationWorkspace -Root $localFolder
        Save-InputCopy $before (Join-Path $capture 'before.json')
        $intentPath = Get-BatchPath $next 'intent'
        Write-MigrationJson -Path $intentPath -Data ([pscustomobject]@{
            schemaVersion=1; batchNumber=$next; planSha256=$PlanHash; previousResultSha256=$previousHash
            profilePath=([IO.Path]::GetFileName($capture)+'/before.json'); profileSha256=$before.sha256
            atUtc=[DateTime]::UtcNow.ToString('o'); productionApproved=$false
        })
        $intent = Read-LocalJson $intentPath
        $state = 'awaiting-observation'
    }
    if ($Mode -in @('Begin','Template')) {
        if ($state -ne 'awaiting-observation') { throw 'Only an open observation can export its checklist.' }
        $template = New-RecorderMoveReviewTemplate -Before $base.data -Sequence $sequence -BatchNumber $next -PlanHash $PlanHash -IntentHash $intent.sha256 -BaselineHash $base.sha256
        $output = New-MigrationWorkspace -Root $localFolder
        $path = Join-Path $output 'batch-review-template.json'
        Write-MigrationJson -Path $path -Data $template
        [pscustomobject]@{ status=$state; batchNumber=$next; hardwareIds=$sequence.batches[$next-1].hardwareIds; cameraIds=$sequence.batches[$next-1].cameraIds; reviewTemplate=$path; executionAllowed=$false; retirementAllowed=$false }
        return
    }
    if ($state -ne 'awaiting-observation' -or $Confirmation -cne 'REGISTRAR RESULTADO DE ENSAYO') { throw 'Open observation and explicit review confirmation required.' }
    $after = Read-ObservedProfile $Profile
    $check = Test-RecorderMoveCheckpoint -Before $base.data -After $after.data -Sequence $sequence -CompletedBatches $next
    $capture = New-MigrationWorkspace -Root $localFolder
    Save-InputCopy $after (Join-Path $capture 'after.json')
    $relative = [IO.Path]::GetFileName($capture)
    $record = [ordered]@{
        schemaVersion=1; batchNumber=$next; intentSha256=$intent.sha256; profilePath=($relative+'/after.json'); profileSha256=$after.sha256
        atUtc=[DateTime]::UtcNow.ToString('o'); comparison=$check; productionApproved=$false; retirementAllowed=$false
    }
    if ($check.status -ne 'checkpoint-matches-review-required') { $record.status='blocked-topology' }
    else {
        $template = New-RecorderMoveReviewTemplate -Before $base.data -Sequence $sequence -BatchNumber $next -PlanHash $PlanHash -IntentHash $intent.sha256 -BaselineHash $base.sha256
        $review = Read-LocalJson $ResultsFile
        $evidence = Assert-PackageLocalPath -Path $EvidenceFolder
        $assessment = Test-LabFunctionalEvidence -Template $template -Results $review.data -EvidenceFolder $evidence
        Save-InputCopy $review (Join-Path $capture 'review.json')
        $record.resultsPath=($relative+'/review.json'); $record.resultsSha256=$review.sha256
        $record.evidenceFolder=$evidence; $record.assessment=$assessment
        $record.status=if ($assessment.status -eq 'operator-reported-checks-complete-review-required') { 'reviewed' } else { 'blocked-functional' }
    }
    Write-MigrationJson -Path (Get-BatchPath $next 'result') -Data ([pscustomobject]$record)
    [pscustomobject]@{ batchNumber=$next; status=$record.status; resultPath=(Get-BatchPath $next 'result'); productionApproved=$false; retirementAllowed=$false }
}
finally { $lock.Dispose() }
