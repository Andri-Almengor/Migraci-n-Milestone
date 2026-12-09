# Responsibility: assess documented environment requirements and find explicit
# upgrade paths. Release chronology alone never implies a supported transition.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ReleaseOrdinal {
    param([string]$Release)
    if ($Release -notmatch '\A(20[0-9]{2}) R([1-3])\z') { throw 'Expected release like 2024 R2.' }
    return ([int]$Matches[1] * 10 + [int]$Matches[2])
}

function Read-UpgradeCatalog {
    [CmdletBinding()]
    param([string]$Path = (Join-Path $PSScriptRoot '../config/compatibility/catalog.json'))
    $catalog = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($catalog.schemaVersion -ne 1) { throw 'Unsupported compatibility catalog schema.' }
    $seen = @{}
    foreach ($release in @($catalog.releases)) {
        $null = Get-ReleaseOrdinal $release.id
        $key = "$($release.edition)|$($release.id)"
        if ($seen.ContainsKey($key) -or -not $release.source.StartsWith('https://www.milestonesys.com/')) {
            throw 'Invalid or duplicate requirement entry.'
        }
        $seen[$key] = $true
    }
    return $catalog
}

function Find-DocumentedUpgradeRoute {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Catalog,[Parameter(Mandatory)][string]$Edition,[Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Target)
    $start = Get-ReleaseOrdinal $Source
    $end = Get-ReleaseOrdinal $Target
    if ($end -lt $start) { throw 'Downgrades are not supported by this planner.' }
    if ($Source -eq $Target) { return [pscustomobject]@{ status = 'same-release'; releases = @($Source); evidence = @() } }
    $known = @($Catalog.releases | Where-Object edition -eq $Edition | ForEach-Object id)
    if ($Source -notin $known -or $Target -notin $known) {
        return [pscustomobject]@{ status = 'requirements-unknown'; releases = @(); evidence = @() }
    }
    $queue = New-Object 'System.Collections.Generic.Queue[object]'
    $queue.Enqueue([pscustomobject]@{ releases = @($Source); evidence = @() })
    $visited = @{}
    $visited[$Source] = $true
    while ($queue.Count -gt 0) {
        $node = $queue.Dequeue()
        $current = $node.releases[-1]
        foreach ($edge in @($Catalog.routes | Where-Object {
            $_.edition -eq $Edition -and $_.from -eq $current -and $_.status -eq 'vendor-documented'
        })) {
            if ($edge.to -notin $known -or (Get-ReleaseOrdinal $edge.to) -le (Get-ReleaseOrdinal $current) -or
                [string]$edge.source -notmatch '\Ahttps://(?:doc|www|supportcommunity)\.milestonesys\.com/' -or
                [string]::IsNullOrWhiteSpace($edge.conditions)) { throw 'Invalid documented route entry.' }
            # A valid edge beyond the requested target is irrelevant, not corrupt.
            if ((Get-ReleaseOrdinal $edge.to) -gt $end) { continue }
            if ($visited.ContainsKey([string]$edge.to)) { continue }
            $path = [pscustomobject]@{ releases = @($node.releases) + @($edge.to); evidence = @($node.evidence) + @($edge) }
            if ($edge.to -eq $Target) { return [pscustomobject]@{ status = 'documented-review-required'; releases = $path.releases; evidence = $path.evidence } }
            $visited[[string]$edge.to] = $true
            $queue.Enqueue($path)
        }
    }
    return [pscustomobject]@{ status = 'route-unverified'; releases = @(); evidence = @() }
}

function Get-UpgradeEnvironmentAssessment {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Catalog,[Parameter(Mandatory)][string]$Edition,[Parameter(Mandatory)][string]$Release,[int]$WindowsServerYear,[int]$SqlServerYear,[int[]]$DotNetMajors = @())
    $rows = @($Catalog.releases | Where-Object { $_.edition -eq $Edition -and $_.id -eq $Release })
    if ($rows.Count -ne 1) {
        return [pscustomobject]@{ release = $Release; status = 'unknown'; checks = @(); source = $null }
    }
    $row = $rows[0]
    $checks = @(
        [pscustomobject]@{ name = 'WindowsServer'; actual = $WindowsServerYear; status = if (-not $WindowsServerYear) { 'unknown' } elseif ($WindowsServerYear -in $row.windowsServerYears) { 'listed' } else { 'not-listed' } }
        [pscustomobject]@{ name = 'SqlServer'; actual = $SqlServerYear; status = if (-not $SqlServerYear) { 'unknown' } elseif ($SqlServerYear -in $row.sqlServerYears) { 'listed' } else { 'not-listed' } }
        [pscustomobject]@{ name = 'DotNetRuntime'; actual = @($DotNetMajors); status = if ($DotNetMajors.Count -eq 0) { 'unknown' } elseif ($row.dotNetMajor -in $DotNetMajors) { 'listed' } else { 'not-listed' } }
    )
    $status = if (@($checks | Where-Object status -eq 'not-listed').Count) { 'requirements-not-met' }
        elseif (@($checks | Where-Object status -eq 'unknown').Count) { 'unknown' }
        else { 'major-requirements-listed' }
    [pscustomobject]@{ release = $Release; status = $status; checks = $checks; source = $row.source }
}

function New-UpgradeAssessment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Catalog,[Parameter(Mandatory)][string]$Edition,
        [Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$Target,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Installers,
        [int]$WindowsServerYear,[int]$SqlServerYear,[int[]]$DotNetMajors = @()
    )
    $route = Find-DocumentedUpgradeRoute -Catalog $Catalog -Edition $Edition -Source $Source -Target $Target
    $start = Get-ReleaseOrdinal $Source
    $end = Get-ReleaseOrdinal $Target
    $blockers = @('Production installation adapters not certified.', 'Exact edition, build, patches and installer identities need independent verification.', 'Same-version migration and a fresh verified recovery point required before upgrade.')
    if ($route.status -notin @('same-release','documented-review-required')) { $blockers += 'No explicit documented upgrade route in catalog.' }
    $required = @(if ($route.releases.Count) { $route.releases } else { @($Source,$Target) | Select-Object -Unique })
    $installerChecks = @(foreach ($release in $required) {
        $matches = @($Installers | Where-Object release -eq $release)
        $status = if ($matches.Count -ne 1) { 'missing-or-duplicate' }
            elseif ($matches[0].evidence.signatureStatus -ne 'Valid') { 'signature-not-valid' }
            else { 'identity-unverified' }
        if ($status -ne 'identity-unverified') { $blockers += "Installer $release : $status" }
        [pscustomobject]@{ release = $release; status = $status; evidence = if ($matches.Count -eq 1) { $matches[0].evidence } else { $null } }
    })
    $environment = @(foreach ($release in $required) {
        Get-UpgradeEnvironmentAssessment -Catalog $Catalog -Edition $Edition -Release $release -WindowsServerYear $WindowsServerYear -SqlServerYear $SqlServerYear -DotNetMajors $DotNetMajors
    })
    foreach ($entry in $environment) {
        if ($entry.status -ne 'major-requirements-listed') { $blockers += "Environment $($entry.release): $($entry.status)" }
    }
    $warnings = @()
    if ($start -lt 20261 -and $end -ge 20261) {
        $warnings += 'Log Server replaced starting 2026 R1; old logs are not migrated automatically. Review vendor log migration/retention.'
    }
    if ($start -ne $end) {
        $warnings += @('Older recorders have limited backward compatibility; plan matching versions.', 'Failover availability is interrupted during management upgrade.', 'Review legacy device packs, integrations, licensing, certificate trust and encryption.', 'SQL availability groups/mirroring require vendor procedure; do not alter automatically.', 'FIPS-enabled Windows needs a separately approved vendor upgrade procedure; do not change policy automatically.')
    }
    [pscustomobject]@{
        schemaVersion = 1; createdAtUtc = [DateTime]::UtcNow.ToString('o')
        edition = $Edition; source = $Source; target = $Target
        status = 'blocked-assessment-only'; executionAllowed = $false
        route = $route; requiredInstallerReleases = $required; installerChecks = $installerChecks
        environment = $environment; warnings = $warnings; blockers = $blockers
        componentOrderReference = @(
            'Verify central site first when federated/interconnect applies; confirm topology.'
            'Management Server custom upgrade; retain existing database and data.'
            'Failover recording servers if present.'
            'Clients and stream-consuming services before recorders where encryption continuity requires it.'
            'Recording Servers; verify device drivers and live/history after each.'
            'Remote sites and integrations according to vendor procedure.'
        )
        componentOrderSource = 'https://doc.milestonesys.com/xprotect/xprotect-management-client/2026r2/en/upgrade-your-xprotect-vms'
        installationGuidance = 'Use the official version-specific installer. Fresh-install Arguments.xml parameters are not upgrade configuration. No installer is launched.'
    }
}

# Planning only: explicit component worklist from a single observed site.
# No installer launch, version inference from names, or certified route claims.
function New-UpgradeComponentReview {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Assessment,[Parameter(Mandatory)]$Profile,
        [Parameter(Mandatory)][string]$ProfileHash,[Parameter(Mandatory)][string]$CatalogHash,
        [string]$SourceBuild,[string]$TargetBuild)
    Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1') -ErrorAction Stop
    foreach ($hash in @($ProfileHash,$CatalogHash)) {
        if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid upgrade review basis hash.' }
    }
    if ($Assessment.executionAllowed -ne $false -or $Profile.operatorRole -ne 'Destination') { throw 'Destination observation and blocked assessment required.' }
    if ($SourceBuild -and $SourceBuild -notmatch '\A[0-9]+(?:\.[0-9]+){1,3}\z') { throw 'Invalid source build.' }
    if ($TargetBuild -and $TargetBuild -notmatch '\A[0-9]+(?:\.[0-9]+){1,3}\z') { throw 'Invalid target build.' }
    $topology=Get-RoleSwapTopology -Profile $Profile
    $issues=New-Object 'System.Collections.Generic.List[string]'
    foreach ($issue in @(Get-TopologyStateIssues -Topology $topology -Label 'upgrade baseline')) { $issues.Add($issue) }
    $productProbe=@($Profile.probes | Where-Object { $_.name -eq 'products' -and $_.status -eq 'ok' })
    $observedVersion=$null
    if ($productProbe.Count -eq 1) {
        $products=@($productProbe[0].data | Where-Object DisplayName -match '(?i)XProtect.*Management Server')
        if ($products.Count -eq 1 -and $products[0].DisplayVersion) { $observedVersion=[string]$products[0].DisplayVersion }
    }
    if (-not $SourceBuild -or -not $TargetBuild) { $issues.Add('Exact source and target registered builds required.') }
    if (-not $observedVersion -or $observedVersion -cne $SourceBuild) { $issues.Add('Management registered version absent or differs from declared source build.') }
    if ($Assessment.source -ne $Assessment.target -and $SourceBuild -and $SourceBuild -eq $TargetBuild) { $issues.Add('Distinct releases cannot use an identical declared build.') }
    if ($Assessment.route.status -notin @('same-release','documented-review-required')) { $issues.Add('No explicit documented route; no upgrade launch permitted.') }
    foreach ($check in $Assessment.installerChecks) {
        if ($check.status -ne 'identity-unverified') { $issues.Add("Installer $($check.release): $($check.status)") }
        elseif (-not $check.evidence.PSObject.Properties['signer'] -or $check.evidence.signer -notmatch '(?i)Milestone Systems' -or $check.evidence.sha256 -notmatch '\A[A-Fa-f0-9]{64}\z') { $issues.Add("Installer $($check.release): vendor signer or hash not established.") }
    }
    foreach ($envCheck in $Assessment.environment) { if ($envCheck.status -ne 'major-requirements-listed') { $issues.Add("Environment $($envCheck.release): $($envCheck.status)") } }
    $components=@(
        [pscustomobject]@{ order=1; component='Management Server'; identity=$Profile.computerName; action='Review exact release path, license, SQL/CNF backup and rollback checkpoint; use vendor Custom/Keep for upgrade.'; status='not-tested' }
        [pscustomobject]@{ order=2; component='Failover recorders'; identity='site'; action='Discover failover inventory and plan loss of failover during upgrade; verify recovery before continuing.'; status='not-tested' }
        [pscustomobject]@{ order=3; component='Clients and stream services'; identity='site'; action='Inventory clients and stream consumers; confirm encryption and compatibility order.'; status='not-tested' }
        foreach ($id in @($topology.recorders.Keys | Sort-Object)) {
            $cameraCount=@($topology.cameras.Values | Where-Object recorderId -eq $id).Count
            [pscustomobject]@{ order=4; component='Recording Server'; identity=$id; action="Verify exact build, Device Pack, storage and retention; upgrade individually only by approved vendor procedure. Verify $cameraCount observed cameras and historical playback before proceeding."; status='not-tested' }
        }
        [pscustomobject]@{ order=5; component='Integrations and remote sites'; identity='site'; action='Check federation/interconnect, mobile, plugins, rules, alarms, logs and access; verify dependency-specific order.'; status='not-tested' }
        [pscustomobject]@{ order=6; component='Final verification'; identity='site'; action='Compare all GUIDs and states, live video, historical/new playback, Evidence Locks, SQL integrity, retention and recovery readiness.'; status='not-tested' }
    )
    if ($Assessment.source -eq $Assessment.target) {
        foreach ($component in $components) { $component.status='same-release-migration-review'; $component.action='No release upgrade planned. Verify exact builds and normal same-version migration dependencies, recording and history.' }
    }
    [pscustomobject]@{
        schemaVersion=1; mode='UpgradeComponentReviewOnly'; status='blocked-review-only'; siteId=$topology.siteId; host=$Profile.computerName
        edition=$Assessment.edition; sourceRelease=$Assessment.source; targetRelease=$Assessment.target; sourceBuild=$SourceBuild; targetBuild=$TargetBuild
        observedManagementVersion=$observedVersion; profileSha256=$ProfileHash; catalogSha256=$CatalogHash; route=$Assessment.route
        components=$components; issues=@($issues.ToArray()); warnings=$Assessment.warnings
        recorderCount=$topology.recorders.Count; cameraCount=$topology.cameras.Count
        releaseCompatibilityCertified=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
Export-ModuleMember -Function Read-UpgradeCatalog, Find-DocumentedUpgradeRoute, Get-UpgradeEnvironmentAssessment, New-UpgradeAssessment, New-UpgradeComponentReview
