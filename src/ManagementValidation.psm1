# Responsibility: compare observed configuration after same-version restoration.
# Configuration identity does not prove connectivity, permissions or playback.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1')

function New-ManagementValidationReport {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Origin,[Parameter(Mandatory)]$After,[Parameter(Mandatory)]$RestoreReport,[Parameter(Mandatory)][string]$ExpectedManifestHash)
    if ($RestoreReport.schemaVersion -ne 1 -or $RestoreReport.status -ne 'lab-configuration-sql-restored' -or
        $RestoreReport.productionApproved -ne $false -or $RestoreReport.checkDb -ne 'passed' -or
        $RestoreReport.manifestSha256 -ne $ExpectedManifestHash -or $After.computerName -ne $RestoreReport.host -or
        $Origin.computerName -eq $After.computerName -or $Origin.operatorRole -ne 'Origin' -or $After.operatorRole -ne 'Destination') {
        throw 'Matching lab restore and observed profiles required.'
    }
    $before = Get-RoleSwapTopology -Profile $Origin
    $current = Get-RoleSwapTopology -Profile $After
    $issues = @(Get-TopologyStateIssues -Topology $before -Label 'baseline') + @(Get-TopologyStateIssues -Topology $current -Label 'after')
    if ($before.siteId -ne $current.siteId) { $issues += 'Site identity differs.' }
    foreach ($kind in @('recorders','hardware','cameras')) {
        $old = $before.$kind
        $new = $current.$kind
        foreach ($id in $old.Keys) {
            if (-not $new.ContainsKey($id)) { $issues += "Missing $kind GUID: $id"; continue }
            if ($kind -ne 'recorders' -and ($old[$id].recorderId -ne $new[$id].recorderId -or $old[$id].enabled -ne $new[$id].enabled)) {
                $issues += "Changed $kind assignment or state: $id"
            }
            if ($kind -eq 'cameras' -and ($old[$id].hardwareId -ne $new[$id].hardwareId -or $old[$id].recordingEnabled -ne $new[$id].recordingEnabled)) {
                $issues += "Changed camera hardware or recording state: $id"
            }
        }
        foreach ($id in $new.Keys) { if (-not $old.ContainsKey($id)) { $issues += "Unexpected $kind GUID: $id" } }
    }
    [pscustomobject]@{
        schemaVersion = 1; createdAtUtc = [DateTime]::UtcNow.ToString('o')
        status = if ($issues.Count) { 'configuration-differences-detected' } else { 'observed-configuration-matches-review-required' }
        manifestSha256 = $ExpectedManifestHash; host = $After.computerName
        baselineCounts = [pscustomobject]@{ recorders = $before.recorders.Count; hardware = $before.hardware.Count; cameras = $before.cameras.Count }
        observedCounts = [pscustomobject]@{ recorders = $current.recorders.Count; hardware = $current.hardware.Count; cameras = $current.cameras.Count }
        issues = $issues; productionApproved = $false; upgradeApproved = $false
        manualChecks = @(
            'Confirm original edition, exact build, patches and license.',
            'Enter original system configuration password only through vendor recovery UI.',
            'Verify SQL binding, account permissions, certificates and service registration.',
            'Verify users, roles, rules, alarms, events, time profiles and integrations.',
            'Keep lab isolated; use authorized test devices for live and playback checks.',
            'Verify recorder communication and historical media separately during controlled cutover.',
            'Create and verify fresh configuration backup before considering an upgrade.'
        )
        functionalValidation = 'not-performed'
    }
}
Export-ModuleMember -Function New-ManagementValidationReport
