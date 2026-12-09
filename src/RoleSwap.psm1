# Responsibility: compare XProtect topology before and after a planned role swap.
# Never move devices, rewrite recorder identities, delete media or stop services.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function ConvertTo-TopologyId {
    param($Value)
    $id = [guid]::Empty
    if (-not [guid]::TryParse([string]$Value,[ref]$id) -or $id -eq [guid]::Empty) {
        throw 'Missing or invalid topology GUID.'
    }
    return $id.ToString()
}

function Get-ObservedField {
    param($Item,[string]$Name)
    if ($null -ne $Item -and $Item.PSObject.Properties[$Name]) { return $Item.$Name }
}

function Get-TopologyStateIssues {
    param([Parameter(Mandatory)]$Topology,[Parameter(Mandatory)][string]$Label)
    foreach ($device in $Topology.hardware.Values) {
        if ($device.enabled -isnot [bool]) { "Unknown hardware enabled state ($Label): $($device.id)" }
    }
    foreach ($camera in $Topology.cameras.Values) {
        if ($camera.enabled -isnot [bool] -or $camera.recordingEnabled -isnot [bool]) { "Unknown camera enabled/recording state ($Label): $($camera.id)" }
    }
}
function Get-RoleSwapTopology {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Profile)
    if (-not $Profile.PSObject.Properties['advancedProbes']) { throw 'Advanced XProtect inventory required.' }
    $probe = @($Profile.advancedProbes | Where-Object { $_.name -eq 'xprotectConfiguration' -and $_.status -eq 'observed' })
    if ($probe.Count -ne 1 -or $probe[0].data.status -ne 'observed') { throw 'XProtect topology not observed.' }
    $data = $probe[0].data
    $sites = @($data.sites | ForEach-Object { ConvertTo-TopologyId $_.id })
    if ($sites.Count -ne 1) { throw 'Phase 07 supports only a single observed site; federation requires separate review.' }
    $recorders = @{}
    $hardware = @{}
    $cameras = @{}
    foreach ($node in @($data.recorders)) {
        $recorderId = ConvertTo-TopologyId $node.recorder.id
        if ($recorders.ContainsKey($recorderId)) { throw 'Duplicate recorder ID.' }
        $recorders[$recorderId] = $node
        if (@($node.hardware).Count -ne $node.hardwareCount) { throw 'Hardware count inconsistent.' }
        foreach ($unit in @($node.hardware)) {
            $hardwareId = ConvertTo-TopologyId $unit.hardware.id
            if ($hardware.ContainsKey($hardwareId)) { throw 'Duplicate hardware ID.' }
            $hardware[$hardwareId] = [pscustomobject]@{
                id = $hardwareId; recorderId = $recorderId; name = Get-ObservedField $unit.hardware 'name'
                enabled = Get-ObservedField $unit.hardware 'enabled'
            }
            if (@($unit.cameras).Count -ne $unit.cameraCount) { throw 'Camera count inconsistent.' }
            foreach ($camera in @($unit.cameras)) {
                $cameraId = ConvertTo-TopologyId $camera.id
                if ($cameras.ContainsKey($cameraId)) { throw 'Duplicate camera ID.' }
                $cameras[$cameraId] = [pscustomobject]@{
                    id = $cameraId; recorderId = $recorderId; hardwareId = $hardwareId
                    name = Get-ObservedField $camera 'name'
                    enabled = Get-ObservedField $camera 'enabled'
                    recordingEnabled = Get-ObservedField $camera 'recordingEnabled'
                }
            }
        }
    }
    if ($recorders.Count -ne $data.recorderCount) { throw 'Recorder count inconsistent.' }
    [pscustomobject]@{ siteId = $sites[0]; recorders = $recorders; hardware = $hardware; cameras = $cameras }
}

function New-RoleSwapAssessment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Origin,
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][guid]$OldRecorderId,
        [guid]$NewRecorderId = [guid]::Empty,
        $AfterProfile,
        [ValidateSet('KeepOldRecorder','VerifiedExport','RetentionExpired','Undecided')][string]$HistoryStrategy = 'Undecided'
    )
    if ($Origin.operatorRole -ne 'Origin' -or $Destination.operatorRole -ne 'Destination' -or
        $Origin.computerName -eq $Destination.computerName) { throw 'Distinct origin and destination profiles required.' }
    $before = Get-RoleSwapTopology -Profile $Origin
    $oldId = ConvertTo-TopologyId $OldRecorderId
    if (-not $before.recorders.ContainsKey($oldId)) { throw 'Selected source recorder is absent from baseline.' }
    $newId = if ($NewRecorderId -ne [guid]::Empty) { ConvertTo-TopologyId $NewRecorderId } else { $null }
    if ($newId -eq $oldId) { throw 'Hardware move requires distinct recorder identities.' }
    if ($AfterProfile -and -not $newId) { throw 'Post-move comparison requires target recorder ID.' }

    $movingHardware = @($before.hardware.Values | Where-Object recorderId -eq $oldId | Sort-Object id)
    $movingCameras = @($before.cameras.Values | Where-Object recorderId -eq $oldId | Sort-Object id)
    $blockers = @(
        'No certified production move, installation or service retirement adapter exists.',
        'Confirm recorder IDs map to physical hosts B and A and belong to the same site.',
        'Confirm exact release, edition, device packs, licenses, certificates, storage and recording capacity.',
        'Validate management cutover, remaining recorders and integrations before moving hardware.',
        'Configuration inventory does not prove live video, playable recordings, audio or evidence locks.',
        'Do not retire B recording service until independently verified history disposition.'
    )
    if ('ManagementServer' -notin $Origin.detectedRoles -or 'RecordingServer' -notin $Destination.detectedRoles) { $blockers += 'Expected original server roles not detected.' }
    if ($movingHardware.Count -eq 0) { $blockers += 'No hardware observed on selected source recorder; verify permissions and coverage.' }
    if (-not $newId) { $blockers += 'New recorder ID not yet observed or selected.' }
    if ($HistoryStrategy -eq 'Undecided') { $blockers += 'History strategy must be selected and independently reviewed.' }

    $after = $null
    $issues = @()
    $unknownBaseline = @(Get-TopologyStateIssues -Topology $before -Label 'baseline')
    if ($unknownBaseline.Count) { $blockers += 'Baseline device states incomplete; verify in Management Client.' }
    if ($AfterProfile) {
        if ($AfterProfile.operatorRole -ne 'Destination' -or $AfterProfile.computerName -ne $Destination.computerName) {
            throw 'Post-move profile must be collected on management destination B.'
        }
        $after = Get-RoleSwapTopology -Profile $AfterProfile
        if ($after.siteId -ne $before.siteId) { throw 'Site identity differs from baseline.' }
        $issues += $unknownBaseline
        $issues += @(Get-TopologyStateIssues -Topology $after -Label 'after')
        if (-not $after.recorders.ContainsKey($newId)) { $issues += 'Target recorder absent after move.' }
        if (-not $after.recorders.ContainsKey($oldId)) { $issues += 'Old recorder absent; history access at risk.' }
        foreach ($recorder in $before.recorders.Keys) {
            if (-not $after.recorders.ContainsKey($recorder)) { $issues += "Previously observed recorder missing: $recorder" }
        }
        foreach ($device in $before.hardware.Values) {
            $expected = if ($device.recorderId -eq $oldId) { $newId } else { $device.recorderId }
            if (-not $after.hardware.ContainsKey($device.id)) { $issues += "Hardware missing: $($device.id)"; continue }
            $actual = $after.hardware[$device.id]
            if ($actual.recorderId -ne $expected) { $issues += "Unexpected hardware owner: $($device.id)" }
            if ($actual.enabled -ne $device.enabled) { $issues += "Hardware enabled state differs: $($device.id)" }
        }
        foreach ($camera in $before.cameras.Values) {
            $expected = if ($camera.recorderId -eq $oldId) { $newId } else { $camera.recorderId }
            if (-not $after.cameras.ContainsKey($camera.id)) { $issues += "Camera missing: $($camera.id)"; continue }
            $actual = $after.cameras[$camera.id]
            if ($actual.recorderId -ne $expected -or $actual.hardwareId -ne $camera.hardwareId) { $issues += "Unexpected camera mapping: $($camera.id)" }
            if ($actual.enabled -ne $camera.enabled -or $actual.recordingEnabled -ne $camera.recordingEnabled) { $issues += "Camera enabled/recording state differs: $($camera.id)" }
        }
        foreach ($id in $after.hardware.Keys) { if (-not $before.hardware.ContainsKey($id)) { $issues += "New hardware requires review: $id" } }
        foreach ($id in $after.cameras.Keys) { if (-not $before.cameras.ContainsKey($id)) { $issues += "New camera requires review: $id" } }
        if ($issues.Count -gt 0) { $blockers += 'Topology differences require review.' }
    }
    else { $blockers += 'Post-move inventory has not been collected.' }

    $cameraChecks = @(foreach ($camera in $movingCameras) {
        $observed = if ($after -and $after.cameras.ContainsKey($camera.id)) { $after.cameras[$camera.id].recorderId } else { $null }
        [pscustomobject]@{
            cameraId = $camera.id; hardwareId = $camera.hardwareId; name = $camera.name
            baselineEnabled = $camera.enabled; baselineRecordingEnabled = $camera.recordingEnabled
            expectedRecorderId = $newId; observedRecorderId = $observed
            liveVideo = 'not-tested'; newRecordingPlayback = 'not-tested'; preMovePlayback = 'not-tested'
            evidenceLocks = 'not-reviewed'; evidenceReference = $null
        }
    })
    [pscustomobject]@{
        schemaVersion = 1; createdAtUtc = [DateTime]::UtcNow.ToString('o')
        status = 'blocked-assessment-only'; executionAllowed = $false; retirementAllowed = $false
        originHost = $Origin.computerName; destinationHost = $Destination.computerName; siteId = $before.siteId
        oldRecorderId = $oldId; newRecorderId = $newId
        oldRecorder = $before.recorders[$oldId].recorder
        oldStorage = @($before.recorders[$oldId].storage)
        targetStorage = if ($after -and $after.recorders.ContainsKey($newId)) { @($after.recorders[$newId].storage) } else { @() }
        hardwareToMove = $movingHardware; cameraChecks = $cameraChecks
        baselineRecorderCount = $before.recorders.Count; baselineCameraCount = $before.cameras.Count
        postMoveRecorderCount = if ($after) { $after.recorders.Count } else { $null }
        postMoveCameraCount = if ($after) { $after.cameras.Count } else { $null }
        topologyComparison = if (-not $after) { 'not-performed' } elseif ($issues.Count) { 'differences-detected' } else { 'observed-mappings-match' }
        topologyIssues = $issues; historyStrategy = $HistoryStrategy
        historyValidation = 'not-performed'; blockers = $blockers
        steps = @(
            'Validate B as Management Server and confirm A management role is no longer active.'
            'Install and register A as a distinct recording server; verify compatible device packs and target storage.'
            'Confirm source B recorder remains connected and old recordings/evidence locks protected.'
            'Capture baseline and select hardware; use supported Move Hardware wizard with recording destination.'
            'Compare post-move topology; verify live, new recording playback and pre-move playback per applicable camera.'
            'Keep B recorder available for old recordings unless approved export, expiration or supported media transition is verified.'
            'Review evidence locks, required retention and non-camera devices before any removal.'
            'Validate all other recorders, alarms, permissions and rollback plan.'
        )
    }
}
Export-ModuleMember -Function Get-RoleSwapTopology, New-RoleSwapAssessment, Get-TopologyStateIssues
