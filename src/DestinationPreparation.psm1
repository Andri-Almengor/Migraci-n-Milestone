# Responsibility: compare observed installations and produce a blocked cutover proposal.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-ProfileProductRows {
    param($Profile)
    $probe = @($Profile.probes | Where-Object { $_.name -eq 'products' -and $_.status -eq 'ok' })
    if ($probe.Count -ne 1) { return }
    foreach ($product in @($probe[0].data)) {
        if ($null -eq $product -or -not $product.PSObject.Properties['DisplayName'] -or
            -not $product.PSObject.Properties['DisplayVersion'] -or -not $product.DisplayName) { continue }
        [pscustomobject]@{ name = [string]$product.DisplayName; version = [string]$product.DisplayVersion }
    }
}

function Compare-MigrationProducts {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Origin, [Parameter(Mandatory)]$Destination)
    $source = @(Get-ProfileProductRows $Origin)
    $target = @(Get-ProfileProductRows $Destination)
    foreach ($product in $source) {
        $matches = @($target | Where-Object name -eq $product.name)
        $state = if ($matches.Count -eq 0) { 'not-observed-on-destination' }
            elseif ($product.version -and @($matches | Where-Object version -eq $product.version).Count -gt 0) { 'matching-registered-version' }
            else { 'version-differs-or-unknown' }
        [pscustomobject]@{ product = $product.name; originVersion = $product.version; destinationVersions = @($matches | ForEach-Object version); comparison = $state }
    }
    foreach ($product in $target) {
        if ($product.name -notin @($source | ForEach-Object name)) {
            [pscustomobject]@{ product = $product.name; originVersion = $null; destinationVersions = @($product.version); comparison = 'destination-only-preserve-until-reviewed' }
        }
    }
}

function New-DestinationPreparation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Origin,
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)]$Installer,
        [Parameter(Mandatory)]$PackageVerification
    )
    if ($Origin.operatorRole -ne 'Origin' -or $Destination.operatorRole -ne 'Destination' -or
        $Origin.computerName -eq $Destination.computerName -or $PackageVerification.originHost -ne $Origin.computerName -or
        $PackageVerification.status -ne 'hashes-verified') { throw 'Distinct matching profiles and verified package required.' }
    $blockers = @(
        'Exact edition, build, patches and installer identity require verification.',
        'SQL binding, supported OS/SQL requirements and capacity require confirmation.',
        'No automatic production installation adapter has been certified.',
        'SQL restore rehearsal and XProtect functional validation required.',
        'Cutover, network identity, certificates, license and service accounts require approval.',
        'Preserve destination recorder and historical media; no automatic removal.'
    )
    if ($Installer.signatureStatus -ne 'Valid') { $blockers += 'Installer signature not valid.' }
    if ($Origin.status -ne 'collected' -or $Destination.status -ne 'collected') { $blockers += 'Inventory incomplete.' }
    [pscustomobject]@{
        schemaVersion = 1
        createdAtUtc = [DateTime]::UtcNow.ToString('o')
        status = 'blocked-preparation-only'
        executionAllowed = $false
        originHost = $Origin.computerName
        destinationHost = $Destination.computerName
        destinationDetectedRoles = @($Destination.detectedRoles)
        originalInstaller = $Installer
        productComparison = @(Compare-MigrationProducts -Origin $Origin -Destination $Destination)
        sourceProbes = @($Origin.probes | Where-Object { $_.name -in @('services','sqlInstances','network','volumes','iis','certificates','operatingSystem') })
        destinationProbes = @($Destination.probes | Where-Object { $_.name -in @('services','sqlInstances','network','volumes','iis','certificates','operatingSystem') })
        blockers = $blockers
        manualCheckpoints = @(
            'Verify provenance and perform isolated SQL restore rehearsal.',
            'Confirm original edition/build and official custom installation procedure.',
            'Choose copied local SQL or retained remote SQL with independent rollback plan.',
            'Obtain original license and configuration password; never persist secrets.',
            'Confirm network identity, accounts and certificates; isolate new management services.',
            'Install matching original release and components using supported procedure.',
            'Restore configuration using version-specific vendor procedure; do not blindly apply CNF plus SQL.',
            'Validate configuration, recorder registration, live/history, users, alarms and integrations before upgrade.'
        )
    }
}
Export-ModuleMember -Function Compare-MigrationProducts, New-DestinationPreparation
