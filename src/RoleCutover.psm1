# Read-only role cutover assessment. Service state is a sampled observation,
# not proof of network fencing, SQL ownership, or continuous recording.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1') -ErrorAction Stop
Import-Module (Join-Path $PSScriptRoot 'RecorderMoveSequence.psm1') -ErrorAction Stop

function Get-CutoverServiceState {
    param($Profile,[string]$Name)
    $probe=@($Profile.probes | Where-Object name -eq 'services')
    if ($probe.Count -ne 1 -or $probe[0].status -ne 'ok') { return 'Unknown' }
    $rows=@($probe[0].data | Where-Object Name -eq $Name)
    if ($rows.Count -eq 0) { return 'NotObserved' }
    if ($rows.Count -ne 1 -or $rows[0].State -notin @('Running','Stopped')) { return 'Unknown' }
    return [string]$rows[0].State
}
function Compare-RoleCutoverObservation {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Baseline,[Parameter(Mandatory)]$A,[Parameter(Mandatory)]$B,
        [Parameter(Mandatory)][string]$HostB,[Parameter(Mandatory)][string]$ManagementService,
        [Parameter(Mandatory)][string]$RecordingService,[Parameter(Mandatory)][guid]$OldRecorder,
        [guid]$NewRecorder=[guid]::Empty)
    if ($A.computerName -ne $Baseline.computerName -or $B.computerName -ne $HostB -or $A.computerName -eq $B.computerName -or $A.operatorRole -ne 'Origin' -or $B.operatorRole -ne 'Destination') { throw 'Unexpected A/B profile identities.' }
    if ($ManagementService -eq $RecordingService -or [string]::IsNullOrWhiteSpace($ManagementService) -or [string]::IsNullOrWhiteSpace($RecordingService)) { throw 'Distinct observed service names required.' }
    $original=Get-RoleSwapTopology -Profile $Baseline
    $old=$OldRecorder.ToString(); $new=$NewRecorder.ToString()
    if (-not $original.recorders.ContainsKey($old) -or ($NewRecorder -ne [guid]::Empty -and ($original.recorders.ContainsKey($new) -or $new -eq $old))) { throw 'Original and new recorder identities invalid.' }
    $am=Get-CutoverServiceState $A $ManagementService
    $bm=Get-CutoverServiceState $B $ManagementService
    $br=Get-CutoverServiceState $B $RecordingService
    $ar=Get-CutoverServiceState $A $RecordingService
    $issues=New-Object 'System.Collections.Generic.List[string]'
    $status='stop-unknown-or-intermediate'
    if ($br -ne 'Running') { $issues.Add('Original B recording service not observed running.') }
    if ($am -eq 'Running' -and $bm -eq 'Running') { $issues.Add('Both management services observed running: isolate and reconcile; no automatic action.'); $status='stop-dual-management' }
    elseif ($br -eq 'Running' -and $am -eq 'Running' -and $bm -in @('Stopped','NotObserved') -and $ar -in @('Stopped','NotObserved')) { $status='before-cutover-observed' }
    elseif ($br -eq 'Running' -and $am -in @('Stopped','NotObserved') -and $bm -eq 'Running') {
        try {
            $current=Get-RoleSwapTopology -Profile $B
            $expected=[pscustomobject]@{ host=$HostB; siteId=$original.siteId; recorders=@($original.recorders.Keys); hardware=@($original.hardware.Values); cameras=@($original.cameras.Values); productionApproved=$false }
            if ($NewRecorder -eq [guid]::Empty) {
                $target=New-Object 'System.Collections.Generic.List[string]'
                foreach ($key in $original.recorders.Keys) { if (-not $current.recorders.ContainsKey($key)) { $issues.Add("Missing original recorder: $key") } }
                foreach ($kind in @('hardware','cameras')) {
                    foreach ($key in $original.$kind.Keys) {
                        if (-not $current.$kind.ContainsKey($key)) { $issues.Add("Missing $kind : $key"); continue }
                        $aRow=$original.$kind[$key]; $bRow=$current.$kind[$key]
                        if ($aRow.recorderId -ne $bRow.recorderId -or $aRow.enabled -isnot [bool] -or $bRow.enabled -isnot [bool] -or $aRow.enabled -ne $bRow.enabled) { $issues.Add("Changed $kind : $key") }
                        if ($kind -eq 'cameras' -and ($aRow.hardwareId -ne $bRow.hardwareId -or $aRow.recordingEnabled -isnot [bool] -or $bRow.recordingEnabled -isnot [bool] -or $aRow.recordingEnabled -ne $bRow.recordingEnabled)) { $issues.Add("Changed camera configuration: $key") }
                    }
                    foreach ($key in $current.$kind.Keys) { if (-not $original.$kind.ContainsKey($key)) { $issues.Add("Unexpected $kind : $key") } }
                }
                if ($original.siteId -ne $current.siteId -or $original.recorders.Count -ne $current.recorders.Count -or $ar -notin @('Stopped','NotObserved')) { $issues.Add('Unexpected site, recorder set or active A recorder before registration.') }
                if ($issues.Count -eq 0) { $status='management-on-b-observed-review-required' }
            } else {
                $candidate=[pscustomobject]@{ managementHost=$HostB; siteId=$current.siteId; sourceRecorder=$old; targetRecorder=$new; recorders=@($current.recorders.Keys); hardware=@($current.hardware.Values); cameras=@($current.cameras.Values); productionApproved=$false }
                $comparison=Compare-IntegratedMigrationBasis -Management $expected -Transition $candidate
                foreach ($issue in $comparison.issues) { $issues.Add($issue) }
                if ($ar -ne 'Running') { $issues.Add('New A recorder not observed running.') }
                if ($current.recorders.ContainsKey($new) -and @($current.recorders[$new].storage).Count -lt 1) { $issues.Add('No storage observed for new recorder.') }
                if ($issues.Count -eq 0) { $status='roles-observed-hardware-not-moved-review-required' }
            }
        } catch { $issues.Add('Current B topology unavailable or invalid.') }
    }
    if ($status -eq 'stop-unknown-or-intermediate' -and $issues.Count -eq 0) { $issues.Add('Service combination not an approved checkpoint; inspect both hosts.') }
    [pscustomobject]@{ status=$status; siteId=$original.siteId; hostA=$A.computerName; hostB=$B.computerName
        oldRecorder=$old; newRecorder=if ($NewRecorder -ne [guid]::Empty) { $new } else { $null }
        services=[pscustomobject]@{ managementA=$am; managementB=$bm; recordingA=$ar; recordingB=$br }
        issues=@($issues.ToArray()); observationOnly=$true; physicalIdentityVerified=$false
        continuousRecordingVerified=$false; rollbackAllowed=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false }
}
function New-RoleCutoverTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Plan,[Parameter(Mandatory)][string]$PlanHash)
    $checks=@(
        @('isolation','site','Confirm authorized isolated A/B rehearsal, unique identities, no production connectivity, recoverable snapshots and independent operator approval.'),
        @('backup','site','Verify final SQL and CNF backup, exact build, SQL topology and recovery test; preserve the system configuration password and original license separately.'),
        @('exclusive-management',$Plan.hostA,'Verify old management instance is isolated before activating B; check SQL binding, services, IIS, certificates and DNS. Never run both active against the same configuration.'),
        @('registration',$Plan.hostB,'Verify every recorder registration, original GUID and management URL; plan interruptions individually if the address changes; validate all other services and clients.'),
        @('historical-media',$Plan.oldRecorder,'Verify B recorder and old storage, playback samples and Evidence Locks; no deletion or retirement.'),
        @('new-recorder',$Plan.hostA,'Verify A as a distinct newly registered recorder, correct build, Device Pack, target storage and no hardware moved yet.'),
        @('functional','site','Verify user login, roles, rules, events, integrations, live video and recording/playback after cutover.'),
        @('recovery','site','Document recovery point, service/network fencing, SQL changes and recorder bindings; if interrupted stop and reconcile before any rollback. Do not restore over newer configuration or start duplicate identities.')
    )
    [pscustomobject]@{ schemaVersion=1; mode='RoleCutoverObservationReview'; configSha256=$PlanHash; validationSha256=$Plan.originSha256; manifestSha256=$Plan.manifestSha256
        host=$Plan.hostB; siteId=$Plan.siteId; operator=''
        checks=@(foreach ($row in $checks) { [pscustomobject]@{ id=$row[0]; subjectId=$row[1]; instruction=$row[2]; result='not-tested'; evidenceFile=''; evidenceSha256='' } })
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false }
}
Export-ModuleMember -Function Compare-RoleCutoverObservation, New-RoleCutoverTemplate
