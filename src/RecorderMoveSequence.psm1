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
        [Parameter(Mandatory)][ValidateRange(0,2147483647)][int]$CompletedBatches)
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
Export-ModuleMember -Function New-RecorderMoveSequence, Test-RecorderMoveCheckpoint, New-RecorderMoveReviewTemplate
