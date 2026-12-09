# Responsibility: record operator-observed laboratory checks. No network, SQL,
# service changes, camera movement, or automatic production approval.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1') -ErrorAction Stop

function New-LabFunctionalTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Basis)
    foreach ($field in @('configSha256','validationSha256','manifestSha256')) {
        if ($Basis.$field -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid functional basis hash.' }
    }
    if ($Basis.productionApproved -ne $false -or @($Basis.recorders).Count -lt 1 -or @($Basis.cameras).Count -lt 1) { throw 'Nonempty laboratory basis required.' }
    $checks = New-Object 'System.Collections.Generic.List[object]'
    function Add-Check([string]$Id,[string]$Subject,[string]$Instruction) {
        $checks.Add([pscustomobject]@{ id=$Id; subjectId=$Subject; instruction=$Instruction; result='not-tested'; evidenceFile=''; evidenceSha256='' })
    }
    Add-Check 'environment' 'lab' 'Confirm isolated network, authorized license, exact XProtect build, SQL and Windows.'
    Add-Check 'coverage' 'lab' 'Compare complete inventory with Management Client, including disabled and non-camera devices.'
    Add-Check 'sql-binding' 'lab' 'Verify Management Server uses the reviewed disposable SQL database.'
    Add-Check 'services' 'lab' 'Verify service registration, restart and connectivity after recovery.'
    Add-Check 'security' 'lab' 'Check test users, roles, permissions, certificates and configuration password recovery.'
    Add-Check 'rules-events' 'lab' 'Check rules, alarms, events, time profiles and configured integrations.'
    Add-Check 'snapshot-recovery' 'lab' 'Demonstrate approved snapshot or checkpoint recovery in isolated lab.'
    Add-Check 'lab-history' 'lab' 'Check playback of authorized lab recordings made before a controlled transition; not production history.'
    $seenRecorders = @{}
    foreach ($recorder in @($Basis.recorders | Sort-Object)) {
        $parsed = [guid]::Empty
        if (-not [guid]::TryParse([string]$recorder,[ref]$parsed) -or $parsed -eq [guid]::Empty -or $seenRecorders.ContainsKey($parsed.ToString())) { throw 'Invalid or duplicate recorder GUID.' }
        $id = $parsed.ToString()
        $seenRecorders[$id] = $true
        Add-Check "recorder-$id" $id 'Verify this isolated test recorder is registered, connected and has expected storage.'
    }
    $seenCameras = @{}
    foreach ($camera in @($Basis.cameras | Sort-Object id)) {
        $parsed = [guid]::Empty
        if (-not [guid]::TryParse([string]$camera.id,[ref]$parsed) -or $parsed -eq [guid]::Empty -or $seenCameras.ContainsKey($parsed.ToString()) -or
            -not $seenRecorders.ContainsKey([string]$camera.recorderId) -or $camera.enabled -isnot [bool] -or $camera.recordingEnabled -isnot [bool]) { throw 'Invalid camera identity or unknown state.' }
        $id = $parsed.ToString()
        $seenCameras[$id] = $true
        Add-Check "camera-$id-state" $id 'Verify expected enabled/recording configuration in Management Client.'
        if ($camera.enabled) {
            Add-Check "camera-$id-live" $id 'Verify live video in Smart Client using the isolated test device.'
            if ($camera.recordingEnabled) { Add-Check "camera-$id-new" $id 'Trigger authorized test recording and verify new playback.' }
            else { Add-Check "camera-$id-no-recording" $id 'Verify recording remains disabled according to the test configuration.' }
        }
        else { Add-Check "camera-$id-disabled" $id 'Verify disabled device remains disabled; do not enable it for this test.' }
    }
    [pscustomobject]@{
        schemaVersion=1; mode='IsolatedLabFunctionalEvidence'; configSha256=$Basis.configSha256
        validationSha256=$Basis.validationSha256; manifestSha256=$Basis.manifestSha256
        host=$Basis.host; siteId=$Basis.siteId; operator=''; checks=@($checks.ToArray())
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}

function Test-LabFunctionalEvidence {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Template,[Parameter(Mandatory)]$Results,[Parameter(Mandatory)][string]$EvidenceFolder)
    foreach ($field in @('schemaVersion','mode','configSha256','validationSha256','manifestSha256','host','siteId')) {
        if ([string]$Template.$field -cne [string]$Results.$field) { throw "Functional evidence basis mismatch: $field" }
    }
    if ($Results.productionApproved -ne $false -or $Results.retirementAllowed -ne $false -or $Results.upgradeApproved -ne $false -or
        [string]::IsNullOrWhiteSpace($Results.operator) -or ([string]$Results.operator).Length -gt 120) { throw 'Named operator and blocked approval flags required.' }
    $root = Assert-PackageLocalPath -Path $EvidenceFolder
    if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Existing protected evidence folder required.' }
    $expected = @{}
    foreach ($check in $Template.checks) { $expected[$check.id] = $check }
    $seen = @{}
    $rows = @(foreach ($row in @($Results.checks)) {
        if (-not $expected.ContainsKey([string]$row.id) -or $seen.ContainsKey([string]$row.id)) { throw 'Unexpected or duplicate functional check.' }
        $check = $expected[$row.id]
        $seen[$row.id] = $true
        if ($row.subjectId -cne $check.subjectId -or $row.instruction -cne $check.instruction -or
            $row.result -cnotin @('not-tested','passed','failed')) { throw 'Modified check or invalid result.' }
        $hash = $null
        if ($row.result -eq 'not-tested') {
            if ($row.evidenceFile -or $row.evidenceSha256) { throw 'Untested check cannot have completion evidence.' }
        }
        else {
            if ($row.evidenceFile -notmatch '\A[A-Za-z0-9][A-Za-z0-9_.-]{0,126}\.(txt|json|csv|png|jpg|jpeg|pdf|mp4)\z' -or
                $row.evidenceSha256 -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Passed and failed checks require a local evidence filename and SHA-256.' }
            $path = Assert-PackageLocalPath -Path (Join-Path $root $row.evidenceFile)
            $item = Get-Item -LiteralPath $path -Force
            if ($item.PSIsContainer -or $item.Length -lt 1 -or $item.Length -gt 1GB) { throw 'Evidence file missing, empty or above 1GB.' }
            $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
            if ($hash -ne $row.evidenceSha256) { throw 'Functional evidence file hash mismatch.' }
        }
        [pscustomobject]@{ id=$check.id; subjectId=$check.subjectId; result=$row.result; evidenceSha256=$hash }
    })
    if ($seen.Count -ne $expected.Count) { throw 'Missing required functional checks.' }
    $passed = @($rows | Where-Object result -eq 'passed').Count
    $failed = @($rows | Where-Object result -eq 'failed').Count
    $pending = @($rows | Where-Object result -eq 'not-tested').Count
    [pscustomobject]@{
        schemaVersion=1; mode=$Template.mode; configSha256=$Template.configSha256; validationSha256=$Template.validationSha256
        manifestSha256=$Template.manifestSha256; host=$Template.host; siteId=$Template.siteId
        createdAtUtc=[DateTime]::UtcNow.ToString('o'); operator=$Results.operator
        status=if ($failed) { 'functional-failures-reported' } elseif ($pending) { 'functional-checks-pending' } else { 'operator-reported-checks-complete-review-required' }
        counts=[pscustomobject]@{ total=$rows.Count; passed=$passed; failed=$failed; pending=$pending }
        checks=$rows; evidenceVerification='file-hashes-only-not-content-or-authenticity'
        productionHistoryValidation='not-performed'; productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
Export-ModuleMember -Function New-LabFunctionalTemplate, Test-LabFunctionalEvidence
