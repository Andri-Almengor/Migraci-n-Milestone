# Responsibility: deterministic recorder migration batches and cumulative comparison.
# Read-only planning/observation. Does not call MoveHardware or modify XProtect.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1') -ErrorAction Stop

function New-RecorderMoveSequence {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)][guid]$SourceRecorder,
        [Parameter(Mandatory)][guid]$TargetRecorder,[ValidateRange(1,50)][int]$BatchSize=5)
    if ($Before.operatorRole -ne 'Destination' -or [string]::IsNullOrWhiteSpace($Before.computerName)) { throw 'Capture baseline on the new management host B.' }
    $topology = Get-RoleSwapTopology -Profile $Before
    $source = $SourceRecorder.ToString(); $target = $TargetRecorder.ToString()
    if ($source -eq $target -or -not $topology.recorders.ContainsKey($source) -or -not $topology.recorders.ContainsKey($target)) { throw 'Two distinct observed recorder GUIDs required.' }
    if (@(Get-TopologyStateIssues -Topology $topology -Label 'baseline').Count) { throw 'Unknown device states; compare with Management Client before planning.' }
    $devices = @($topology.hardware.Values | Where-Object recorderId -eq $source | Sort-Object id)
    if (-not $devices.Count) { throw 'No hardware observed on original recorder.' }
    $batches = @(for ($offset=0; $offset -lt $devices.Count;) {
        # Always start with a single hardware unit, including every associated device.
        $size = if ($offset -eq 0) { 1 } else { [Math]::Min($BatchSize,$devices.Count-$offset) }
        $ids = @($devices[$offset..($offset+$size-1)] | ForEach-Object { $_.id })
        [pscustomobject]@{ hardwareIds=$ids; cameraIds=@($topology.cameras.Values | Where-Object { $_.hardwareId -in $ids } | Sort-Object id | ForEach-Object { $_.id }) }
        $offset += $size
    })
    [pscustomobject]@{
        schemaVersion=1; mode='RecorderMoveObservationOnly'; managementHost=$Before.computerName; siteId=$topology.siteId
        sourceRecorder=$source; targetRecorder=$target; batchSize=$BatchSize; batches=$batches
        hardwareCount=$devices.Count; cameraCount=@($topology.cameras.Values | Where-Object recorderId -eq $source).Count
        executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
    }
}

function Test-RecorderMoveCheckpoint {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$After,[Parameter(Mandatory)]$Sequence,
        [Parameter(Mandatory)][ValidateRange(0,2147483647)][int]$CompletedBatches,
        [string[]]$PartialHardwareIds=@())
    # Rebuild plan from baseline to prevent omitted or substituted hardware.
    $expected = New-RecorderMoveSequence -Before $Before -SourceRecorder $Sequence.sourceRecorder -TargetRecorder $Sequence.targetRecorder -BatchSize $Sequence.batchSize
    if ($Sequence.schemaVersion -ne 1 -or $Sequence.mode -ne $expected.mode -or $Sequence.executionAllowed -ne $false -or
        $Sequence.productionApproved -ne $false -or $Sequence.retirementAllowed -ne $false -or
        $Sequence.managementHost -ne $expected.managementHost -or $Sequence.siteId -ne $expected.siteId -or
        $Sequence.hardwareCount -ne $expected.hardwareCount -or $Sequence.cameraCount -ne $expected.cameraCount -or
        @($Sequence.batches).Count -ne @($expected.batches).Count -or $CompletedBatches -gt @($expected.batches).Count) { throw 'Sequence no longer matches original baseline.' }
    for ($i=0; $i -lt $expected.batches.Count; $i++) {
        if (($Sequence.batches[$i].hardwareIds -join ',') -cne ($expected.batches[$i].hardwareIds -join ',') -or
            ($Sequence.batches[$i].cameraIds -join ',') -cne ($expected.batches[$i].cameraIds -join ',')) { throw 'Sequence batch identities changed.' }
    }
    if ($After.operatorRole -ne 'Destination' -or $After.computerName -ne $expected.managementHost) { throw 'Capture observations on the same new management host B.' }
    $base = Get-RoleSwapTopology -Profile $Before
    $actual = Get-RoleSwapTopology -Profile $After
    if ($actual.siteId -ne $base.siteId) { throw 'Observed site changed.' }
    $moved = @{}
    for ($i=0; $i -lt $CompletedBatches; $i++) { foreach ($id in $expected.batches[$i].hardwareIds) { $moved[$id]=$true } }
    # Optional partial checkpoint is only for diagnostics of the next batch.
    # Existing callers continue to require complete batches.
    $partialSeen=@{}
    foreach ($id in $PartialHardwareIds) {
        if ($CompletedBatches -ge $expected.batches.Count -or $id -cnotin @($expected.batches[$CompletedBatches].hardwareIds) -or $partialSeen.ContainsKey($id)) { throw 'Invalid partial checkpoint membership.' }
        $partialSeen[$id]=$true
        $moved[$id]=$true
    }
    $issues = @(Get-TopologyStateIssues -Topology $actual -Label 'checkpoint')
    foreach ($kind in @('recorders','hardware','cameras')) {
        $old = $base.$kind; $new = $actual.$kind
        foreach ($id in $old.Keys) {
            if (-not $new.ContainsKey($id)) { $issues += "Missing $kind : $id"; continue }
            if ($kind -eq 'recorders') { continue }
            $entry = $old[$id]
            $hardwareId = if ($kind -eq 'hardware') { $id } else { $entry.hardwareId }
            $owner = if ($moved.ContainsKey($hardwareId)) { $expected.targetRecorder } else { $entry.recorderId }
            if ($new[$id].recorderId -ne $owner -or $new[$id].enabled -ne $entry.enabled) { $issues += "Unexpected $kind assignment/state: $id" }
            if ($kind -eq 'cameras' -and ($new[$id].hardwareId -ne $entry.hardwareId -or $new[$id].recordingEnabled -ne $entry.recordingEnabled)) { $issues += "Camera configuration differs: $id" }
        }
        foreach ($id in $new.Keys) { if (-not $old.ContainsKey($id)) { $issues += "Unexpected $kind : $id" } }
    }
    [pscustomobject]@{
        schemaVersion=1; status=if ($issues.Count) { 'topology-differences-detected' } else { 'checkpoint-matches-review-required' }
        siteId=$base.siteId; managementHost=$expected.managementHost; completedBatches=$CompletedBatches; totalBatches=$expected.batches.Count
        observedHardwareOnSource=@($actual.hardware.Values | Where-Object recorderId -eq $expected.sourceRecorder).Count
        expectedMovedHardware=$moved.Count; issues=$issues; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
    }
}

function Get-RecorderMoveReconciliation {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$Observed,[Parameter(Mandatory)]$Sequence,
        [Parameter(Mandatory)][int]$ReviewedBatches,[Parameter(Mandatory)][ValidateSet('pending','awaiting-observation','blocked-topology','blocked-functional','all-batches-reviewed-no-retirement')][string]$JournalState)
    # Validate the immutable plan and observed site/host before interpreting any device.
    $null=Test-RecorderMoveCheckpoint -Before $Before -After $Before -Sequence $Sequence -CompletedBatches 0
    if ($ReviewedBatches -lt 0 -or $ReviewedBatches -gt $Sequence.batches.Count -or
        (($ReviewedBatches -eq $Sequence.batches.Count) -ne ($JournalState -eq 'all-batches-reviewed-no-retirement'))) { throw 'Invalid journal position.' }
    if ($Observed.operatorRole -ne 'Destination' -or $Observed.computerName -ne $Sequence.managementHost) { throw 'Observation host differs.' }
    $actual=Get-RoleSwapTopology -Profile $Observed
    if ($actual.siteId -ne $Sequence.siteId) { throw 'Observation site differs.' }
    $nextIds=if ($ReviewedBatches -lt $Sequence.batches.Count) { @($Sequence.batches[$ReviewedBatches].hardwareIds) } else { @() }
    $rows=@(foreach ($id in @($nextIds)) {
        if (-not $id) { continue }
        $owner=$null
        $location='missing'
        if ($actual.hardware.ContainsKey($id)) {
            $owner=$actual.hardware[$id].recorderId
            $location=if ($owner -eq $Sequence.sourceRecorder) { 'source' } elseif ($owner -eq $Sequence.targetRecorder) { 'target' } else { 'unexpected-recorder' }
        }
        [pscustomobject]@{ hardwareId=$id; recorderId=$owner; location=$location }
    })
    $atSource=@($rows | Where-Object location -eq 'source').Count
    $atTarget=@($rows | Where-Object location -eq 'target').Count
    $unknown=$rows.Count-$atSource-$atTarget
    $movedIds=@($rows | Where-Object location -eq 'target' | ForEach-Object hardwareId)
    $comparison=Test-RecorderMoveCheckpoint -Before $Before -After $Observed -Sequence $Sequence -CompletedBatches $ReviewedBatches -PartialHardwareIds $movedIds
    $status=if ($comparison.status -ne 'checkpoint-matches-review-required' -or $unknown) { 'unexpected-topology-stop' }
        elseif ($JournalState -in @('blocked-topology','blocked-functional')) { 'journal-blocked-review-required' }
        elseif ($JournalState -eq 'all-batches-reviewed-no-retirement') { 'reviewed-topology-matches-history-unverified' }
        elseif ($JournalState -eq 'pending' -and $atTarget -gt 0) { 'movement-without-intent-stop' }
        elseif ($JournalState -eq 'pending') { 'pending-baseline-matches' }
        elseif ($atTarget -eq 0) { 'open-batch-on-source-no-retry' }
        elseif ($atSource -eq 0) { 'open-batch-on-target-functional-review-required' }
        else { 'partial-movement-stop' }
    $guidance=switch ($status) {
        'pending-baseline-matches' { 'Pending batch has no recorded intent. Verify lab preconditions before using the normal workflow.' }
        'open-batch-on-target-functional-review-required' { 'All current hardware is observed on target. Check task history, live video, new recordings and original playback before recording results.' }
        'open-batch-on-source-no-retry' { 'Hardware remains on source. A delayed task may still exist. Inspect official task state and reconcile manually; never resubmit based on topology alone.' }
        'partial-movement-stop' { 'Some hardware is observed on target. Stop; inspect each official task and recording availability. No automatic retry or rollback.' }
        default { 'Stop and review the existing journal and official tools. No automatic retry, rollback, completion or recorder retirement.' }
    }
    [pscustomobject]@{
        schemaVersion=1; mode='RecorderMoveReconciliationOnly'; status=$status; journalState=$JournalState
        siteId=$Sequence.siteId; managementHost=$Sequence.managementHost; reviewedBatches=$ReviewedBatches
        batchNumber=if ($ReviewedBatches -lt $Sequence.batches.Count) { $ReviewedBatches+1 } else { $null }
        counts=[pscustomobject]@{ total=$rows.Count; source=$atSource; target=$atTarget; unknown=$unknown }
        hardware=$rows; comparison=$comparison; guidance=$guidance
        taskCompletionVerified=$false; functionalCompletionVerified=$false; automaticRetryAllowed=$false
        executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
    }
}

function New-RecorderMoveReviewTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$Sequence,[Parameter(Mandatory)][int]$BatchNumber,
        [Parameter(Mandatory)][string]$PlanHash,[Parameter(Mandatory)][string]$IntentHash,[Parameter(Mandatory)][string]$BaselineHash)
    if ($BatchNumber -lt 1 -or $BatchNumber -gt $Sequence.batches.Count) { throw 'Invalid batch number.' }
    foreach ($hash in @($PlanHash,$IntentHash,$BaselineHash)) { if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid review hash.' } }
    $topology = Get-RoleSwapTopology -Profile $Before
    $batch = $Sequence.batches[$BatchNumber-1]
    $checks = New-Object 'System.Collections.Generic.List[object]'
    function Add-Review([string]$Id,[string]$Subject,[string]$Instruction) {
        $checks.Add([pscustomobject]@{ id=$Id; subjectId=$Subject; instruction=$Instruction; result='not-tested'; evidenceFile=''; evidenceSha256='' })
    }
    Add-Review 'source-retained' $Sequence.sourceRecorder 'Verify source recorder and its original media are still accessible; no retirement or deletion.'
    Add-Review 'target-storage' $Sequence.targetRecorder 'Verify target recorder connectivity, capacity, retention and expected recording storage.'
    Add-Review 'non-camera-devices' 'batch' 'Review all associated audio, inputs/outputs, metadata and rules; document absence if none.'
    Add-Review 'clients' 'batch' 'Verify authorized test clients reconnect and remaining recorders are unaffected.'
    foreach ($id in @($batch.cameraIds)) {
        $camera=$topology.cameras[$id]
        Add-Review "camera-$id-state" $id 'Verify original enabled and recording settings.'
        if ($camera.enabled) {
            Add-Review "camera-$id-live" $id 'Verify live video after move.'
            if ($camera.recordingEnabled) { Add-Review "camera-$id-new" $id 'Verify newly recorded video is playable on target.' }
            else { Add-Review "camera-$id-no-recording" $id 'Verify configured recording remains disabled.' }
        }
        else { Add-Review "camera-$id-disabled" $id 'Verify device remains disabled.' }
        Add-Review "camera-$id-old" $id 'Check pre-move playback at representative times; if no history exists, document verified absence.'
        Add-Review "camera-$id-locks" $id 'Verify Evidence Lock and retention requirements, including documented absence.'
    }
    [pscustomobject]@{
        schemaVersion=1; mode='RecorderBatchReview'; configSha256=$PlanHash; validationSha256=$IntentHash; manifestSha256=$BaselineHash
        host=$Sequence.managementHost; siteId=$Sequence.siteId; operator=''; checks=@($checks.ToArray())
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
# Independent post-migration sampling; never certifies complete history.
function New-RecorderHistoryTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$Sequence,
        [Parameter(Mandatory)][string]$PlanHash,[Parameter(Mandatory)][string]$LastResultHash,[Parameter(Mandatory)][string]$BaselineHash)
    foreach ($hash in @($PlanHash,$LastResultHash,$BaselineHash)) {
        if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid history basis hash.' }
    }
    $null=Test-RecorderMoveCheckpoint -Before $Before -After $Before -Sequence $Sequence -CompletedBatches 0
    $topology=Get-RoleSwapTopology -Profile $Before
    $checks=New-Object 'System.Collections.Generic.List[object]'
    function Add-HistoryCheck([string]$Id,[string]$Subject,[string]$Instruction) {
        $checks.Add([pscustomobject]@{ id=$Id; subjectId=$Subject; instruction=$Instruction; result='not-tested'; evidenceFile=''; evidenceSha256='' })
    }
    Add-HistoryCheck 'source-online-media' $Sequence.sourceRecorder 'Verify original recorder is online and recording and archive storage is accessible. Do not delete or retire.'
    Add-HistoryCheck 'source-retention' $Sequence.sourceRecorder 'Document recording/archive retention, capacity, upcoming expiry and client preservation requirements. Escalate gaps or imminent expiry.'
    Add-HistoryCheck 'target-recording-storage' $Sequence.targetRecorder 'Verify destination recording/archives, assigned storage, capacity and retention.'
    Add-HistoryCheck 'site-locks' 'site' 'Review Evidence Lock inventory, permissions, protected periods and expiry including indefinite locks. Never unlock for this check.'
    Add-HistoryCheck 'remote-retrievals' 'site' 'Review edge-storage and remote retrievals; document canceled or pending retrievals and gaps.'
    Add-HistoryCheck 'preservation-owner' 'site' 'Document responsible reviewer, required retention, verified export needs and protected storage. Keep original recorder.'
    foreach ($camera in @($topology.cameras.Values | Where-Object recorderId -eq $Sequence.sourceRecorder | Sort-Object id)) {
        $id=$camera.id
        $prefix="history-$id"
        Add-HistoryCheck "$prefix-baseline" $id 'Document pre-move available time range, known gaps, recording rules, retention and verified lack of history if applicable. Include UTC and camera GUID.'
        Add-HistoryCheck "$prefix-old-early" $id 'Play early representative pre-move footage; document UTC, duration, camera GUID and result, or verified absence. Unexplained gaps fail.'
        Add-HistoryCheck "$prefix-old-middle" $id 'Play distinct middle pre-move sample; record UTC, duration and result or verified absence or short range. Unexplained gaps fail.'
        Add-HistoryCheck "$prefix-old-cutover" $id 'Play pre-move footage nearest documented cutover; record UTC, duration, interruption or verified absence.'
        Add-HistoryCheck "$prefix-locks" $id 'Verify camera Evidence Locks and associated audio/metadata where applicable, protected intervals and expiry or verified absence.'
        if ($camera.enabled -and $camera.recordingEnabled) {
            Add-HistoryCheck "$prefix-new" $id 'Play newly recorded footage after cutover; document UTC, duration and target storage evidence. Live video is insufficient.'
        } else {
            Add-HistoryCheck "$prefix-config" $id 'Verify disabled/non-recording configuration unchanged. Do not enable recording for this review. Historical checks still apply.'
        }
        Add-HistoryCheck "$prefix-disposition" $id 'Document required history kept on original recorder and any independently verified export; list gaps and protection needs. Keep original recorder.'
    }
    [pscustomobject]@{
        schemaVersion=1; mode='RecorderHistorySampleReview'; configSha256=$PlanHash; validationSha256=$LastResultHash; manifestSha256=$BaselineHash
        host=$Sequence.managementHost; siteId=$Sequence.siteId; operator=''; checks=@($checks.ToArray())
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
function New-RecorderPreHistoryTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$Sequence,[Parameter(Mandatory)][string]$PlanHash,[Parameter(Mandatory)][string]$BaselineHash)
    $template=New-RecorderHistoryTemplate -Before $Before -Sequence $Sequence -PlanHash $PlanHash -LastResultHash $PlanHash -BaselineHash $BaselineHash
    $template.mode='RecorderPreHistorySampleReview'
    $template.checks=@($template.checks | Where-Object { $_.id -notmatch '^history-.*-(new|config|disposition)$' })
    foreach ($row in $template.checks) {
        if ($row.id -like '*-old-cutover') { $row.instruction='Before moving any hardware, record the latest available representative sample. Record UTC, duration and GUID or verified absence; repeat the same interval after migration.' }
        elseif ($row.id -like '*-old-early' -or $row.id -like '*-old-middle') { $row.instruction+=' Capture now before the first move; retain exact UTC interval for later repetition.' }
    }
    return $template
}

function Get-RecorderHistoryEvidenceComparison {
    [CmdletBinding()]
    param($PreAssessment,[Parameter(Mandatory)]$PostAssessment)
    $prior=@{}
    if ($PreAssessment) { foreach ($row in $PreAssessment.checks) { $prior[$row.id]=$row } }
    $rows=@(foreach ($row in @($PostAssessment.checks | Where-Object id -match '^history-.*-(baseline|old-early|old-middle|old-cutover|locks)$')) {
        $pre=if ($prior.ContainsKey($row.id)) { $prior[$row.id] } else { $null }
        [pscustomobject]@{
            checkId=$row.id; cameraId=$row.subjectId
            beforeResult=if ($pre) { $pre.result } else { 'not-captured' }
            beforeEvidenceSha256=if ($pre) { $pre.evidenceSha256 } else { $null }
            afterResult=$row.result; afterEvidenceSha256=$row.evidenceSha256
            status=if (-not $pre) { 'baseline-not-captured' } elseif ($pre.result -eq 'passed' -and $row.result -eq 'passed') { 'both-reported-review-same-utc-required' } else { 'comparison-pending-or-failed' }
            sameIntervalVerified=$false
        }
    })
    [pscustomobject]@{ baselineAvailable=[bool]$PreAssessment; rows=$rows; sameIntervalVerified=$false; fullHistoricalCoverageVerified=$false; retirementAllowed=$false }
}
# Cross-stage correlation, not a production gate. Only allow the newly
# registered empty target recorder to differ from the management basis.
function Compare-IntegratedMigrationBasis {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Management,[Parameter(Mandatory)]$Transition)
    $issues=New-Object 'System.Collections.Generic.List[string]'
    if ($Management.host -ine $Transition.managementHost) { $issues.Add('Management host differs.') }
    if ($Management.siteId -ine $Transition.siteId) { $issues.Add('Site differs.') }
    if ($Management.productionApproved -ne $false -or $Transition.productionApproved -ne $false) { throw 'Unapproved evidence only.' }
    if ($Transition.sourceRecorder -notin @($Management.recorders)) { $issues.Add('Original recorder absent from reviewed management basis.') }
    if ($Transition.targetRecorder -in @($Management.recorders)) { $issues.Add('Target recorder is not a new identity relative to reviewed management basis.') }
    $expectedRecorders=@(@($Management.recorders)+@($Transition.targetRecorder) | Sort-Object -Unique)
    if (($expectedRecorders -join ',') -cne (@($Transition.recorders | Sort-Object) -join ',')) { $issues.Add('Recorder set differs.') }
    foreach ($kind in @('hardware','cameras')) {
        $old=@{}
        $new=@{}
        foreach ($item in @($Management.$kind)) {
            if ($old.ContainsKey([string]$item.id)) { throw 'Duplicate management identity.' }
            $old[[string]$item.id]=$item
        }
        foreach ($item in @($Transition.$kind)) {
            if ($new.ContainsKey([string]$item.id)) { throw 'Duplicate transition identity.' }
            $new[[string]$item.id]=$item
        }
        foreach ($id in $old.Keys) {
            if (-not $new.ContainsKey($id)) { $issues.Add("Missing $kind : $id"); continue }
            $a=$old[$id]; $b=$new[$id]
            if ($a.enabled -isnot [bool] -or $b.enabled -isnot [bool] -or $a.recorderId -ne $b.recorderId -or $a.enabled -ne $b.enabled) { $issues.Add("Changed or unknown $kind state : $id") }
            if ($kind -eq 'cameras' -and ($a.hardwareId -ne $b.hardwareId -or $a.recordingEnabled -isnot [bool] -or $b.recordingEnabled -isnot [bool] -or $a.recordingEnabled -ne $b.recordingEnabled)) { $issues.Add("Changed camera binding or recording state : $id") }
        }
        foreach ($id in $new.Keys) { if (-not $old.ContainsKey($id)) { $issues.Add("Unexpected $kind : $id") } }
    }
    [pscustomobject]@{ status=if ($issues.Count) { 'cross-stage-differences-stop' } else { 'cross-stage-identities-match-review-required' }; issues=@($issues.ToArray()); executionAllowed=$false; productionApproved=$false; retirementAllowed=$false }
}
# Operator-reviewed checklist for a single isolated pilot. No network effects.
function New-RecorderApiPilotTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Sequence,[Parameter(Mandatory)][string]$PlanHash,
        [Parameter(Mandatory)][string]$IntentHash,[Parameter(Mandatory)][string]$LabConfigHash)
    foreach ($hash in @($PlanHash,$IntentHash,$LabConfigHash)) {
        if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid pilot basis hash.' }
    }
    if (@($Sequence.batches[0].hardwareIds).Count -ne 1) { throw 'Single hardware pilot required.' }
    $checks=@(
        @('isolated-lab','site','Confirm disposable isolated lab, no production camera, recorder, SQL or management connectivity; approved snapshot and recovery plan.'),
        @('release-contract','site','Record installed edition, exact release/build and official version-specific REST contract; confirm destinationRecordingServer is a string reference. Do not probe using POST.'),
        @('gateway-identity','site','Verify local Gateway TLS certificate, exact site GUID, authorized temporary token and permissions.'),
        @('source-online',$Sequence.sourceRecorder,'Confirm original recorder is online, physically identified, accessible and retained with its recordings; never force an offline source move.'),
        @('target-online',$Sequence.targetRecorder,'Verify distinct new recorder, all recording storages online, expected recording storage assignment, capacity and retention; API destination selection does not select storage.'),
        @('device-pack',$Sequence.targetRecorder,'Verify identical Device Pack versions and target network connectivity to every associated test device.'),
        @('pre-history','site','Review preserved pre-move playback samples, Evidence Locks, retention, and any edge retrievals; ensure no outstanding retrieval requiring preservation.'),
        @('single-pilot',$Sequence.batches[0].hardwareIds[0],'Confirm exact pilot hardware GUID and associated cameras/devices, no simultaneous move or manual attempt, and explicit operator authorization.')
    )
    [pscustomobject]@{
        schemaVersion=1; mode='RecorderApiPilotPreflight'; configSha256=$PlanHash; validationSha256=$IntentHash; manifestSha256=$LabConfigHash
        host=$Sequence.managementHost; siteId=$Sequence.siteId; operator=''
        checks=@(foreach ($item in $checks) { [pscustomobject]@{ id=$item[0]; subjectId=$item[1]; instruction=$item[2]; result='not-tested'; evidenceFile=''; evidenceSha256='' } })
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
Export-ModuleMember -Function New-RecorderMoveSequence, Test-RecorderMoveCheckpoint, New-RecorderMoveReviewTemplate, Get-RecorderMoveReconciliation, New-RecorderHistoryTemplate, New-RecorderPreHistoryTemplate, Get-RecorderHistoryEvidenceComparison, Compare-IntegratedMigrationBasis, New-RecorderApiPilotTemplate
