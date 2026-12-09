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
# Review of an externally performed upgrade. Never authorizes retry/rollback.
function Get-UpgradePostObservation {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Review,[Parameter(Mandatory)]$Before,[Parameter(Mandatory)]$After)
    Import-Module (Join-Path $PSScriptRoot 'RoleSwap.psm1') -ErrorAction Stop
    if ($Review.mode -ne 'UpgradeComponentReviewOnly' -or $Review.executionAllowed -ne $false -or $Review.upgradeApproved -ne $false -or $Review.productionApproved -ne $false) { throw 'Blocked component review required.' }
    if ($Before.operatorRole -ne 'Destination' -or $After.operatorRole -ne 'Destination' -or $Before.computerName -ne $Review.host -or $After.computerName -ne $Review.host) { throw 'Upgrade observation must be from same management host.' }
    $old=Get-RoleSwapTopology -Profile $Before
    $new=Get-RoleSwapTopology -Profile $After
    if ($old.siteId -ne $Review.siteId -or $new.siteId -ne $old.siteId) { throw 'Upgrade observation site differs.' }
    $issues=New-Object 'System.Collections.Generic.List[string]'
    foreach ($issue in @(Get-TopologyStateIssues -Topology $old -Label 'before')+@(Get-TopologyStateIssues -Topology $new -Label 'after')) { $issues.Add($issue) }
    foreach ($kind in @('recorders','hardware','cameras')) {
        foreach ($id in $old.$kind.Keys) {
            if (-not $new.$kind.ContainsKey($id)) { $issues.Add("Missing $kind : $id"); continue }
            if ($kind -eq 'recorders') { continue }
            $a=$old.$kind[$id]; $b=$new.$kind[$id]
            if ($a.recorderId -ne $b.recorderId -or $a.enabled -ne $b.enabled) { $issues.Add("Changed $kind assignment/state : $id") }
            if ($kind -eq 'cameras' -and ($a.hardwareId -ne $b.hardwareId -or $a.recordingEnabled -ne $b.recordingEnabled)) { $issues.Add("Changed camera binding/recording : $id") }
        }
        foreach ($id in $new.$kind.Keys) { if (-not $old.$kind.ContainsKey($id)) { $issues.Add("Unexpected $kind : $id") } }
    }
    $recorderRows=@(foreach ($id in @($old.recorders.Keys | Sort-Object)) {
        if (-not $new.recorders.ContainsKey($id)) { continue }
        $a=$old.recorders[$id]; $b=$new.recorders[$id]
        $av=if ($a.recorder.PSObject.Properties['version']) { $a.recorder.version } else { $null }
        $bv=if ($b.recorder.PSObject.Properties['version']) { $b.recorder.version } else { $null }
        # Storage IDs and exposed fields only; no claim about physical media.
        $as=@{}; $bs=@{}
        foreach ($node in @($a.storage)) {
            $sid=[string]$node.id
            if (-not $sid -or $as.ContainsKey($sid)) { throw 'Missing or duplicate baseline storage identity.' }
            $as[$sid]=$node
        }
        foreach ($node in @($b.storage)) {
            $sid=[string]$node.id
            if (-not $sid -or $bs.ContainsKey($sid)) { throw 'Missing or duplicate observed storage identity.' }
            $bs[$sid]=$node
        }
        if ($as.Count -eq 0 -or $bs.Count -eq 0) { $issues.Add("Storage not observed for recorder: $id") }
        foreach ($sid in $as.Keys) {
            if (-not $bs.ContainsKey($sid)) { $issues.Add("Missing storage: $id / $sid"); continue }
            foreach ($field in @('path','retentionTime','retentionTimeInDays','maxSize')) {
                $p=$as[$sid].PSObject.Properties[$field]; $q=$bs[$sid].PSObject.Properties[$field]
                if (($null -ne $p) -ne ($null -ne $q) -or ($p -and $q -and [string]$p.Value -cne [string]$q.Value)) { $issues.Add("Storage field differs: $id / $sid / $field") }
            }
        }
        foreach ($sid in $bs.Keys) { if (-not $as.ContainsKey($sid)) { $issues.Add("Unexpected storage: $id / $sid") } }
        [pscustomobject]@{ recorderId=$id; beforeVersion=$av; afterVersion=$bv; beforeStorages=$as.Count; afterStorages=$bs.Count; versionCompatibilityVerified=$false }
    })
    function Read-RegisteredBuild($profile) {
        $probe=@($profile.probes | Where-Object { $_.name -eq 'products' -and $_.status -eq 'ok' })
        if ($probe.Count -ne 1) { return $null }
        $products=@($probe[0].data | Where-Object DisplayName -match '(?i)XProtect.*Management Server')
        if ($products.Count -eq 1 -and $products[0].DisplayVersion) { return [string]$products[0].DisplayVersion }
    }
    $beforeBuild=Read-RegisteredBuild $Before
    $afterBuild=Read-RegisteredBuild $After
    if (-not $beforeBuild -or $beforeBuild -cne $Review.sourceBuild -or $beforeBuild -cne $Review.observedManagementVersion) { throw 'Baseline management build does not match review.' }
    $state=if ($issues.Count) { 'topology-or-storage-differences-stop' }
        elseif (-not $afterBuild -or -not $Review.targetBuild) { 'build-unknown-stop' }
        elseif ($Review.sourceRelease -eq $Review.targetRelease -and $Review.sourceBuild -ceq $Review.targetBuild -and $afterBuild -ceq $beforeBuild) { 'same-build-observed-functional-review-required' }
        elseif ($afterBuild -ceq $beforeBuild) { 'original-build-observed-no-retry' }
        elseif ($afterBuild -ceq $Review.targetBuild) { 'target-build-observed-functional-review-required' }
        else { 'unexpected-build-stop' }
    [pscustomobject]@{
        status=$state; siteId=$old.siteId; host=$Review.host; beforeBuild=$beforeBuild; afterBuild=$afterBuild; expectedBuild=$Review.targetBuild
        recorders=$recorderRows; issues=@($issues.ToArray()); routeStatus=$Review.route.status
        routeCertified=$false; topologyCoverageLimited=$true; playbackVerified=$false; sqlIntegrityVerified=$false
        automaticRetryAllowed=$false; rollbackAllowed=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false
    }
}
function New-UpgradePostTemplate {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Review,[Parameter(Mandatory)]$Observation,[Parameter(Mandatory)][string]$ReviewHash,[Parameter(Mandatory)][string]$AfterHash)
    foreach ($hash in @($ReviewHash,$AfterHash,$Review.profileSha256)) { if ($hash -notmatch '\A[A-Fa-f0-9]{64}\z') { throw 'Invalid post-upgrade evidence hash.' } }
    $checks=@(
        @('route-build','site','Independently verify exact edition, builds, patch levels, supported route and installer history. Do not infer route from target build.'),
        @('recovery-point','site','Verify pre-upgrade SQL/CNF backup, checksum, restore rehearsal and recovery point. No automatic rollback or downgrade.'),
        @('sql-integrity','site','Review database availability, vendor schema upgrade and DBCC CHECKDB evidence; do not modify database.'),
        @('management','site','Verify management, login, certificates, licensing, roles, rules, events and integrations.'),
        @('clients-failover','site','Verify clients, encryption, stream consumers, failover and remote sites as applicable; document absence if not applicable.'),
        @('logs','site','Review log retention and migration; document old log accessibility and changes.'),
        foreach ($rec in $Observation.recorders) {
            ,@("recorder-$($rec.recorderId)",$rec.recorderId,'Verify actual recorder build, Device Pack, live video, new and old playback, storage capacity, retention and Evidence Locks for all associated cameras; document gaps.')
        }
    )
    [pscustomobject]@{ schemaVersion=1; mode='UpgradePostObservationReview'; configSha256=$ReviewHash; validationSha256=$AfterHash; manifestSha256=$Review.profileSha256
        host=$Review.host; siteId=$Review.siteId; operator=''
        checks=@(foreach ($row in $checks) { [pscustomobject]@{ id=$row[0]; subjectId=$row[1]; instruction=$row[2]; result='not-tested'; evidenceFile=''; evidenceSha256='' } })
        productionApproved=$false; retirementAllowed=$false; upgradeApproved=$false }
}
Export-ModuleMember -Function Read-UpgradeCatalog, Find-DocumentedUpgradeRoute, Get-UpgradeEnvironmentAssessment, New-UpgradeAssessment, New-UpgradeComponentReview, Get-UpgradePostObservation, New-UpgradePostTemplate
