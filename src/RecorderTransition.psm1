# Responsibility: build and validate small hardware move batches using observed
# GUIDs. The supported Move Hardware wizard remains a manual checkpoint.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1')

function New-RecorderBatchAssessment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Before,[Parameter(Mandatory)][guid]$SourceRecorder,
        [Parameter(Mandatory)][guid]$TargetRecorder,
        [Parameter(Mandatory)][ValidateCount(1,50)][guid[]]$HardwareIds,
        $After
    )
    $baseline = Get-RoleSwapTopology -Profile $Before
    $source = $SourceRecorder.ToString()
    $target = $TargetRecorder.ToString()
    if ($source -eq $target -or -not $baseline.recorders.ContainsKey($source) -or -not $baseline.recorders.ContainsKey($target)) {
        throw 'Distinct existing recorders in same observed site required.'
    }
    $ids = @($HardwareIds | ForEach-Object { $_.ToString() })
    if (@($ids | Sort-Object -Unique).Count -ne $ids.Count) { throw 'Duplicate hardware selection.' }
    foreach ($id in $ids) {
        if (-not $baseline.hardware.ContainsKey($id) -or $baseline.hardware[$id].recorderId -ne $source) { throw 'Selected hardware not on source recorder.' }
    }
    $issues = @(Get-TopologyStateIssues -Topology $baseline -Label 'baseline')
    $current = $null
    if ($After) {
        if ($Before.computerName -ne $After.computerName) { throw 'Capture both observations from the same management host.' }
        $current = Get-RoleSwapTopology -Profile $After
        $issues += @(Get-TopologyStateIssues -Topology $current -Label 'after')
        if ($current.siteId -ne $baseline.siteId) { throw 'Site identity changed.' }
        foreach ($id in $baseline.recorders.Keys) {
            if (-not $current.recorders.ContainsKey($id)) { $issues += "Missing recorder: $id" }
        }
        foreach ($id in $current.recorders.Keys) {
            if (-not $baseline.recorders.ContainsKey($id)) { $issues += "Unexpected recorder: $id" }
        }
        foreach ($kind in @('hardware','cameras')) {
            $old = $baseline.$kind
            $new = $current.$kind
            foreach ($id in $old.Keys) {
                if (-not $new.ContainsKey($id)) { $issues += "Missing $kind : $id"; continue }
                $entry = $old[$id]
                $selected = if ($kind -eq 'hardware') { $id -in $ids } else { $entry.hardwareId -in $ids }
                $expected = if ($selected) { $target } else { $entry.recorderId }
                if ($new[$id].recorderId -ne $expected -or $new[$id].enabled -ne $entry.enabled) { $issues += "Unexpected $kind owner or state: $id" }
                if ($kind -eq 'cameras' -and ($new[$id].hardwareId -ne $entry.hardwareId -or $new[$id].recordingEnabled -ne $entry.recordingEnabled)) { $issues += "Changed camera configuration: $id" }
            }
            foreach ($id in $new.Keys) { if (-not $old.ContainsKey($id)) { $issues += "Unexpected $kind : $id" } }
        }
    }
    $checks = @(foreach ($camera in @($baseline.cameras.Values | Where-Object { $_.hardwareId -in $ids } | Sort-Object id)) {
        [pscustomobject]@{ cameraId = $camera.id; hardwareId = $camera.hardwareId; enabled = $camera.enabled
            recordingEnabled = $camera.recordingEnabled; live = 'not-tested'; newRecording = 'not-tested'; oldRecording = 'not-tested'
            evidenceLocks = 'not-reviewed'; evidenceReference = $null }
    })
    [pscustomobject]@{
        schemaVersion = 1; createdAtUtc = [DateTime]::UtcNow.ToString('o')
        status = if (-not $current) { 'batch-planned' } elseif ($issues.Count) { 'batch-differences-detected' } else { 'batch-topology-matches-review-required' }
        siteId = $baseline.siteId; managementHost = $Before.computerName
        sourceRecorder = $source; targetRecorder = $target; hardwareIds = $ids
        targetStorageObserved = @($baseline.recorders[$target].storage)
        issues = $issues; cameraChecks = $checks; executionAllowed = $false; retirementAllowed = $false
        requiredManualChecks = @('Confirm recorder connectivity, driver versions and target storage capacity.',
            'Move only the selected hardware using official Move Hardware wizard; keep source available.',
            'Review all associated non-camera devices, evidence locks, live and new/old playback.',
            'Stop further batches if topology differs or functional checks fail. Do not delete media or retire source.')
    }
}
Export-ModuleMember -Function New-RecorderBatchAssessment
