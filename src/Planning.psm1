# Responsibility: create a non-executable migration proposal. Unknown compatibility,
# missing evidence and manual checkpoints must remain blocking, never default to safe.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Read-MigrationProfile {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Role)

    $profile = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($field in @('schemaVersion','computerName','operatorRole','detectedRoles','status','probes')) {
        if (-not $profile.PSObject.Properties[$field]) { throw "Missing profile field: $field" }
    }
    if ($profile.schemaVersion -ne 1 -or $profile.operatorRole -ne $Role -or
        [string]::IsNullOrWhiteSpace($profile.computerName)) {
        throw "Invalid or incompatible $Role profile."
    }
    return $profile
}

function Get-InstallerEvidence {
    param([Parameter(Mandatory)][string]$Path)

    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file.PSIsContainer -or $file.Extension -notin @('.exe','.msi','.iso')) {
        throw 'Select an EXE, MSI or ISO installer file.'
    }
    $signature = Get-AuthenticodeSignature -LiteralPath $file.FullName
    $signer = if ($signature.SignerCertificate) { $signature.SignerCertificate.Subject } else { $null }
    [pscustomobject]@{
        fileName = $file.Name
        length = $file.Length
        sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
        signatureStatus = [string]$signature.Status
        signer = $signer
        fileVersion = $file.VersionInfo.FileVersion
        productVersion = $file.VersionInfo.ProductVersion
        compatibility = 'unverified'
    }
}

function New-MigrationPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Origin,
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation,
        [Parameter(Mandatory)]$SourceInstaller,
        $TargetInstaller
    )

    if ($Origin.schemaVersion -ne 1 -or $Destination.schemaVersion -ne 1 -or
        $Origin.operatorRole -ne 'Origin' -or $Destination.operatorRole -ne 'Destination') {
        throw 'Incompatible profile schema or operator roles.'
    }
    if ($Origin.computerName -eq $Destination.computerName) {
        throw 'Origin and destination must be distinct hosts.'
    }
    $upgrade = $Operation -in @('MigrateAndUpgrade','SwapAndUpgrade')
    $swap = $Operation -in @('Swap','SwapAndUpgrade')
    if ($upgrade -and $null -eq $TargetInstaller) { throw 'Target installer required for upgrades.' }

    $blockers = @(
        'Version, edition, build and supported upgrade path not verified.',
        'SQL topology and backup/restore test not verified.',
        'System configuration password, license and certificates require operator verification.',
        'Camera inventory, media retention and recording history preservation not verified.',
        'Production execution adapters are not certified or enabled.'
    )
    if ($Origin.status -ne 'collected' -or $Destination.status -ne 'collected') {
        $blockers += 'One or both inventories are partial.'
    }
    if ('ManagementServer' -notin $Origin.detectedRoles) {
        $blockers += 'Management Server not detected on origin.'
    }
    if ($swap -and 'RecordingServer' -notin $Destination.detectedRoles) {
        $blockers += 'Recording Server not detected on destination.'
    }
    if ($SourceInstaller.signatureStatus -ne 'Valid' -or
        ($upgrade -and $TargetInstaller.signatureStatus -ne 'Valid')) {
        $blockers += 'Installer signature requires independent verification.'
    }

    foreach ($profile in @($Origin, $Destination)) {
        if (-not $profile.PSObject.Properties['advancedProbes']) {
            $blockers += "Advanced evidence missing on $($profile.computerName)."
        }
        else {
            foreach ($requiredProbe in @('sqlMetadata','xprotectConfiguration')) {
                $all = @($profile.advancedProbes | Where-Object { $null -ne $_ -and $_.name -eq $requiredProbe })
                $observed = @($all | Where-Object { $_.status -eq 'observed' -and $null -ne $_.data })
                if ($observed.Count -ne 1 -or $all.Count -ne 1) {
                    $blockers += "Advanced probe $requiredProbe missing, incomplete or ambiguous on $($profile.computerName)."
                }
            }
        }
    }

    $stages = @(
        'Verify inventories, official compatibility and installer identity.',
        'Obtain manual approvals, configuration password and license; map host-specific settings.',
        'Back up original SQL/configuration, test restoration and protect recording history.',
        'Prepare destination, isolate cutover and install matching original version using supported procedure.',
        'Restore configuration to an isolated SQL copy; reconnect and validate management and recorders.',
        'Create a new verified checkpoint before any upgrade or role change.'
    )
    if ($upgrade) {
        $stages += 'Upgrade via verified vendor path; validate each intermediate step and other recorder compatibility.'
    }
    if ($swap) {
        $stages += 'Prepare origin as recorder only after cutover; preserve unique identities and validate camera/history transition.'
        $stages += 'Retire destination recording role only after verified preservation or approved history access strategy.'
    }
    $stages += 'Validate live and historical video, alarms, permissions, licenses and rollback readiness.'

    [pscustomobject]@{
        schemaVersion = 1
        createdAtUtc = [DateTime]::UtcNow.ToString('o')
        operation = $Operation
        origin = $Origin.computerName
        destination = $Destination.computerName
        sourceInstaller = $SourceInstaller
        targetInstaller = $TargetInstaller
        status = 'blocked-planning-only'
        executionAllowed = $false
        blockers = $blockers
        stages = @($stages | ForEach-Object -Begin { $index = 0 } -Process {
            $index++
            [pscustomobject]@{ order = $index; description = $_; status = 'pending' }
        })
    }
}

Export-ModuleMember -Function Read-MigrationProfile, Get-InstallerEvidence, New-MigrationPlan
