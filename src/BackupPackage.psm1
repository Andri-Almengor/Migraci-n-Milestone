# Responsibility: assemble and verify a flat, portable folder of backup artifacts.
# Manifest hashes detect corruption, not authenticity. Never extract archives or
# follow links from an untrusted package. A valid package is not restore approval.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'SqlBackup.psm1')

function Assert-PackageLocalPath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Local path required.' }
    $full = [IO.Path]::GetFullPath($Path)
    if ($full -notmatch '^[A-Za-z]:\\' -or $full.Substring(2).Contains(':')) {
        throw 'Use a local Windows drive, not UNC, device paths or alternate data streams.'
    }
    $drive = New-Object IO.DriveInfo([IO.Path]::GetPathRoot($full))
    if ($drive.DriveType -ne [IO.DriveType]::Fixed) { throw 'Use a fixed local drive for backup staging.' }
    $current = $full
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse points are not allowed.' }
        }
        $parent = [IO.Path]::GetDirectoryName($current)
        if ($parent -eq $current) { break }
        $current = $parent
    }
    return $full
}

function Get-PackageArtifact {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder, [Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$Kind)

    if ($Name -notmatch '\A(?:origin-profile\.json|configuration\.cnf|database-[0-9]{4}\.bak)\z') {
        throw 'Invalid package artifact name.'
    }
    $path = Join-Path $Folder $Name
    $file = Get-Item -LiteralPath $path -Force
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $file.Length -le 0) {
        throw 'Package artifact must be a nonempty regular file.'
    }
    [pscustomobject]@{
        name = $Name
        kind = $Kind
        bytes = $file.Length
        sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
    }
}

function Test-MigrationBackupPackage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)

    $folderPath = Assert-PackageLocalPath -Path $Folder
    $manifestPath = Join-Path $folderPath 'manifest.json'
    $manifestFile = Get-Item -LiteralPath $manifestPath -Force
    if ($manifestFile.PSIsContainer -or ($manifestFile.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $manifestFile.Length -gt 5MB) { throw 'Invalid manifest file.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.schemaVersion -ne 1 -or $manifest.status -ne 'artifacts-created' -or
        $manifest.restoreApproved -ne $false) { throw 'Unknown or incomplete backup manifest.' }

    $seen = @{}
    foreach ($artifact in @($manifest.artifacts)) {
        if ($seen.ContainsKey([string]$artifact.name)) { throw 'Duplicate manifest artifact.' }
        $actual = Get-PackageArtifact -Folder $folderPath -Name $artifact.name -Kind $artifact.kind
        if ($actual.bytes -ne $artifact.bytes -or $actual.sha256 -ne $artifact.sha256) {
            throw "Artifact hash or size mismatch: $($actual.name)"
        }
        $seen[$actual.name] = $actual.kind
    }
    if ($seen['origin-profile.json'] -ne 'origin-profile' -or $seen['configuration.cnf'] -ne 'milestone-manual-configuration') {
        throw 'Required configuration artifacts missing.'
    }
    $profile = Read-MigrationProfile -Path (Join-Path $folderPath 'origin-profile.json') -Role Origin
    if ($profile.computerName -ne $manifest.originHost) { throw 'Profile does not match package origin.' }
    $backups = @($manifest.sqlBackups)
    if ($backups.Count -lt 1) { throw 'SQL backup evidence missing.' }
    $backupNames = @{}
    $databaseNames = @{}
    foreach ($backup in $backups) {
        if ($backup.fileName -notmatch '\Adatabase-[0-9]{4}\.bak\z' -or $seen[$backup.fileName] -ne 'sql-full-copy-only' -or
            $backupNames.ContainsKey([string]$backup.fileName) -or $databaseNames.ContainsKey([string]$backup.database) -or
            [string]::IsNullOrWhiteSpace($backup.database) -or $backup.serverName -ne $manifest.sqlServer -or
            $backup.verification -ne 'sql-verifyonly-checksum-passed' -or $backup.copyOnly -ne $true) {
            throw 'Invalid SQL backup evidence.'
        }
        $backupNames[$backup.fileName] = $true
        $databaseNames[$backup.database] = $true
    }
    if ($seen.Count -ne ($backups.Count + 2)) { throw 'Unexpected manifest artifacts.' }
    $children = @(Get-ChildItem -LiteralPath $folderPath -Force)
    if ($children.Count -ne ($seen.Count + 1) -or @($children | Where-Object {
        $_.PSIsContainer -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ($_.Name -ne 'manifest.json' -and -not $seen.ContainsKey($_.Name))
    }).Count -gt 0) { throw 'Unexpected package entries.' }
    [pscustomobject]@{
        status = 'hashes-verified'
        originHost = $manifest.originHost
        sqlServer = $manifest.sqlServer
        artifactCount = $seen.Count
        authenticity = 'not-verified'
        actualRestoreTest = 'not-performed'
        restoreApproved = $false
    }
}

function New-MigrationBackupPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$OriginProfile,
        [Parameter(Mandatory)][string]$ConfigurationFile,
        [Parameter(Mandatory)][string]$SqlServer,
        [Parameter(Mandatory)][string]$ExpectedServerName,
        [Parameter(Mandatory)][ValidateCount(1,100)][string[]]$Databases,
        [ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$ExpectedOriginHash,
        [ValidatePattern('\A[A-Fa-f0-9]{64}\z')][string]$ExpectedConfigurationHash
    )
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) {
        throw 'Pre-create a restricted staging directory and grant the SQL service necessary access.'
    }
    $originPath = Assert-PackageLocalPath -Path $OriginProfile
    $configPath = Assert-PackageLocalPath -Path $ConfigurationFile
    if ($ExpectedOriginHash -and (Get-FileHash -LiteralPath $originPath -Algorithm SHA256).Hash -ne $ExpectedOriginHash) { throw 'Original profile changed after review.' }
    $profile = Read-MigrationProfile -Path $originPath -Role Origin
    $config = Get-Item -LiteralPath $configPath
    if ($config.PSIsContainer -or $config.Extension -ne '.cnf' -or $config.Length -le 0) {
        throw 'A completed manual Milestone .cnf export is required.'
    }
    if (@($Databases | Sort-Object -Unique).Count -ne $Databases.Count) { throw 'Duplicate database selection.' }

    if ($ExpectedConfigurationHash -and (Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash -ne $ExpectedConfigurationHash) { throw 'Configuration export changed after review.' }
    $selection = Get-SqlBackupSelection -Server $SqlServer
    if ($selection.serverName -ne $ExpectedServerName) { throw 'SQL instance differs from approved selection.' }
    foreach ($name in $Databases) {
        $matches = @($selection.databases | Where-Object { $_.name -ceq $name -and $_.state -eq 'ONLINE' -and -not $_.isEncrypted })
        if ($matches.Count -ne 1) { throw 'Selected database is unavailable, encrypted or not online.' }
    }
    $folder = New-MigrationWorkspace -Root $rootPath
    # Incomplete packages intentionally have no manifest; retain evidence on error.
    try {
        [IO.File]::Copy($originPath, (Join-Path $folder 'origin-profile.json'), $false)
        [IO.File]::Copy($configPath, (Join-Path $folder 'configuration.cnf'), $false)
        $artifacts = @(
            Get-PackageArtifact -Folder $folder -Name 'origin-profile.json' -Kind 'origin-profile'
            Get-PackageArtifact -Folder $folder -Name 'configuration.cnf' -Kind 'milestone-manual-configuration'
        )
        if (($ExpectedOriginHash -and $artifacts[0].sha256 -ne $ExpectedOriginHash) -or
            ($ExpectedConfigurationHash -and $artifacts[1].sha256 -ne $ExpectedConfigurationHash)) { throw 'Copied evidence differs from reviewed inputs.' }
        $backups = @()
        $index = 0
        foreach ($database in $Databases) {
            $index++
            $name = 'database-{0:D4}.bak' -f $index
            Write-Progress -Activity 'SQL COPY_ONLY backup' -Status "Database $index of $($Databases.Count)" -PercentComplete ([int](100 * ($index - 1) / $Databases.Count))
            Write-Host "SQL backup $index / $($Databases.Count): $database"
            $backup = Invoke-SqlCopyOnlyBackup -Server $SqlServer -ExpectedServerName $ExpectedServerName -Database $database -Path (Join-Path $folder $name)
            $backups += $backup
            $artifacts += Get-PackageArtifact -Folder $folder -Name $name -Kind 'sql-full-copy-only'
        }
        Write-Progress -Activity 'SQL COPY_ONLY backup' -Status 'Verifying package integrity' -PercentComplete 100
        $manifest = [pscustomobject]@{
            schemaVersion = 1
            status = 'artifacts-created'
            createdAtUtc = [DateTime]::UtcNow.ToString('o')
            originHost = $profile.computerName
            sqlServer = $ExpectedServerName
            artifacts = $artifacts
            sqlBackups = $backups
            configurationExport = 'operator-supplied-not-restored'
            consistency = 'separate-backups-not-atomic'
            actualRestoreTest = 'not-performed'
            mediaHistory = 'not-included'
            restoreApproved = $false
        }
        Write-MigrationJson -Path (Join-Path $folder 'manifest.json') -Data $manifest
        $verified = Test-MigrationBackupPackage -Folder $folder
        Write-Progress -Activity 'SQL COPY_ONLY backup' -Completed
        [pscustomobject]@{ folder = $folder; verification = $verified }
    }
    catch {
        Write-Warning "Incomplete or unverified package retained at: $folder"
        throw
    }
}

Export-ModuleMember -Function Assert-PackageLocalPath, Get-PackageArtifact, New-MigrationBackupPackage, Test-MigrationBackupPackage
