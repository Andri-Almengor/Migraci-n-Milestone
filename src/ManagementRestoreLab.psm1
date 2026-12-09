# Responsibility: rehearse the vendor scheduled SQL restore on a fresh, isolated
# Management Server lab. Only the explicitly approved configuration database may
# be replaced. No service stop/start, production cutover or automatic rollback.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
foreach ($module in @('BackupPackage','Planning','Inventory','SqlInventory','SqlBackup','Workspace')) {
    Import-Module (Join-Path $PSScriptRoot "$module.psm1") -ErrorAction Stop
}

function Assert-RegisteredManagementVersion {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Origin,[Parameter(Mandatory)]$Lab)
    $versions = @()
    foreach ($profile in @($Origin,$Lab)) {
        $probe = @($profile.probes | Where-Object { $_.name -eq 'products' -and $_.status -eq 'ok' })
        if ($probe.Count -ne 1) { throw 'Management product inventory unavailable.' }
        $products = @($probe[0].data | Where-Object { $_.DisplayName -match '(?i)XProtect.*Management Server' })
        if ($products.Count -ne 1 -or [string]::IsNullOrWhiteSpace($products[0].DisplayVersion)) {
            throw 'Exactly one registered Management Server version required.'
        }
        $versions += [string]$products[0].DisplayVersion
    }
    if ($versions[0] -cne $versions[1]) { throw 'Registered Management Server versions differ.' }
    return $versions[0]
}

function New-ManagementRestoreMapping {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$SourceFiles,[Parameter(Mandatory)][object[]]$TargetFiles)
    # Deliberately narrow initial adapter: exactly one ordinary data and log file.
    if ($SourceFiles.Count -ne 2 -or $TargetFiles.Count -ne 2) { throw 'Only single data/log file databases supported.' }
    foreach ($type in @('D','L')) {
        $source = @($SourceFiles | Where-Object Type -eq $type)
        $target = @($TargetFiles | Where-Object type -eq $type)
        if ($source.Count -ne 1 -or $target.Count -ne 1 -or -not $source[0].IsPresent -or
            $source[0].Size -le 0 -or [string]::IsNullOrWhiteSpace($source[0].LogicalName) -or
            [string]::IsNullOrWhiteSpace($target[0].physicalPath) -or $target[0].physicalPath -notmatch '^[A-Za-z]:\\') {
            throw 'Unsupported restore file mapping.'
        }
        [pscustomobject]@{ logicalName = [string]$source[0].LogicalName; targetPath = [string]$target[0].physicalPath; bytes = [decimal]$source[0].Size; type = $type }
    }
}

function Invoke-ManagementSql {
    param($Connection,[string]$Text,[string]$Path,[switch]$Rows)
    $command = $Connection.CreateCommand()
    $command.CommandText = $Text
    $command.CommandTimeout = 3600
    if ($Path) { $command.Parameters.Add('@path',[Data.SqlDbType]::NVarChar,4000).Value = $Path }
    try {
        if (-not $Rows) { $null = $command.ExecuteNonQuery(); return }
        $reader = $command.ExecuteReader()
        try {
            while ($reader.Read()) {
                $row = [ordered]@{}
                for ($i=0; $i -lt $reader.FieldCount; $i++) {
                    $row[$reader.GetName($i)] = if ($reader.IsDBNull($i)) { $null } else { $reader.GetValue($i) }
                }
                [pscustomobject]$row
            }
        }
        finally { $reader.Dispose() }
    }
    finally { $command.Dispose() }
}

function Assert-ManagementLabStopped {
    $services = @(Get-CimInstance Win32_Service)
    $management = @($services | Where-Object DisplayName -match '(?i)XProtect Management Server')
    $event = @($services | Where-Object DisplayName -match '(?i)XProtect Event Server')
    $iis = @($services | Where-Object Name -eq 'W3SVC')
    if ($management.Count -ne 1 -or $event.Count -ne 1 -or $iis.Count -ne 1) {
        throw 'Expected local Management, Event and IIS services not uniquely identified.'
    }
    # Require all local Milestone services stopped in this dedicated lab.
    $relevant = @($services | Where-Object {
        $_.Name -match 'Milestone|XProtect|VideoOS|^W3SVC$|^WAS$' -or
        $_.DisplayName -match 'Milestone|XProtect|VideoOS'
    })
    if (@($relevant | Where-Object State -ne 'Stopped').Count -gt 0) {
        throw 'Stop all lab XProtect and IIS services manually before restoring.'
    }
}

function Assert-LabConfigurationDatabase {
    param($Connection,[string]$SourceSql,[string]$OriginHost,[string]$DestinationHost,[string]$ExpectedSqlName)
    $identity = @(Invoke-ManagementSql -Connection $Connection -Rows -Text @'
SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) AS serverName,
       CAST(SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS nvarchar(128)) AS physicalHost,
       CAST(SERVERPROPERTY('IsClustered') AS int) AS isClustered,
       CAST(SERVERPROPERTY('IsHadrEnabled') AS int) AS isHadrEnabled,
       CAST(SERVERPROPERTY('ProductMajorVersion') AS int) AS majorVersion,
       IS_SRVROLEMEMBER('sysadmin') AS isSysadmin
'@)
    if ($identity.Count -ne 1 -or $identity[0].physicalHost -ne $env:COMPUTERNAME -or
        $identity[0].physicalHost -in @($OriginHost,$DestinationHost) -or
        $identity[0].serverName -eq $SourceSql -or $identity[0].serverName -ne $ExpectedSqlName -or
        $identity[0].isClustered -ne 0 -or $identity[0].isHadrEnabled -ne 0 -or $identity[0].isSysadmin -ne 1) {
        throw 'Expected separate local standalone laboratory SQL instance required.'
    }
    $rows = @(Invoke-ManagementSql -Connection $Connection -Rows -Text @'
SELECT name, database_id AS databaseId, state_desc AS state, is_encrypted AS encrypted,
       is_read_only AS readOnly, user_access_desc AS accessMode, create_date AS createDate
FROM sys.databases WHERE name = N'Surveillance' AND database_id > 4 AND source_database_id IS NULL;
'@)
    if ($rows.Count -ne 1 -or $rows[0].name -cne 'Surveillance' -or $rows[0].state -ne 'ONLINE' -or
        $rows[0].encrypted -or $rows[0].readOnly -or $rows[0].accessMode -ne 'MULTI_USER') {
        throw 'Expected fresh online unencrypted lab Surveillance database.'
    }
    $sessions = @(Invoke-ManagementSql -Connection $Connection -Rows -Text @'
SELECT session_id FROM sys.dm_exec_sessions
WHERE database_id = DB_ID(N'Surveillance') AND session_id <> @@SPID
UNION SELECT session_id FROM sys.dm_exec_requests
WHERE database_id = DB_ID(N'Surveillance') AND session_id <> @@SPID;
'@)
    if ($sessions.Count -gt 0) { throw 'Lab configuration database has active sessions.' }
    [pscustomobject]@{ identity = $identity[0]; database = $rows[0] }
}

function Invoke-ManagementRestoreLab {
    [CmdletBinding(SupportsShouldProcess,ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$PackageFolder,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedManifestHash,
        [Parameter(Mandatory)][string]$DestinationProfile,
        [Parameter(Mandatory)][string]$InstallRunFolder,
        [Parameter(Mandatory)][string]$SqlServer,
        [Parameter(Mandatory)][string]$ExpectedSqlName,
        [Parameter(Mandatory)][string]$Root
    )
    $package = Assert-PackageLocalPath -Path $PackageFolder
    $null = Test-MigrationBackupPackage -Folder $package
    $manifestPath = Join-Path $package 'manifest.json'
    if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $ExpectedManifestHash) { throw 'Manifest hash mismatch.' }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $origin = Read-MigrationProfile -Path (Join-Path $package 'origin-profile.json') -Role Origin
    $destination = Read-MigrationProfile -Path $DestinationProfile -Role Destination
    if ($origin.computerName -ne $manifest.originHost -or $origin.computerName -eq $destination.computerName -or
        $env:COMPUTERNAME -in @($origin.computerName,$destination.computerName)) { throw 'Separate laboratory host required.' }
    $originArtifact = @($manifest.artifacts | Where-Object name -eq 'origin-profile.json')
    if ($originArtifact.Count -ne 1 -or (Get-FileHash -LiteralPath (Join-Path $package 'origin-profile.json') -Algorithm SHA256).Hash -ne $originArtifact[0].sha256) { throw 'Origin profile hash changed.' }
    $install = Assert-PackageLocalPath -Path $InstallRunFolder
    $intentPath = Assert-PackageLocalPath -Path (Join-Path $install 'lab-install-intent.json')
    $resultPath = Assert-PackageLocalPath -Path (Join-Path $install 'lab-install-result.json')
    $intent = Get-Content -LiteralPath $intentPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $result = Get-Content -LiteralPath $resultPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($intent.schemaVersion -ne 1 -or $result.schemaVersion -ne 1 -or
        $intent.host -ne $env:COMPUTERNAME -or $result.host -ne $env:COMPUTERNAME -or
        $intent.originHost -ne $origin.computerName -or $result.originHost -ne $origin.computerName -or
        $intent.destinationHost -ne $destination.computerName -or $result.destinationHost -ne $destination.computerName -or
        $intent.expectedRole -ne 'ManagementServer' -or $result.expectedRole -ne 'ManagementServer' -or
        $intent.productionApproved -ne $false -or $result.productionApproved -ne $false -or
        $result.status -ne 'installer-returned-success-validation-required' -or $result.exitCode -ne 0 -or
        $intent.installerSha256 -ne $result.installerSha256 -or $intent.reviewedArgumentsSha256 -ne $result.reviewedArgumentsSha256) {
        throw 'Successful matching fresh lab installation evidence required; reboot cases require manual review.'
    }
    $lab = Get-MigrationInventory -Role Destination
    if (-not $lab.elevated -or 'ManagementServer' -notin $lab.detectedRoles -or 'RecordingServer' -in $lab.detectedRoles) { throw 'Dedicated Management-only lab and administrator required.' }
    $version = Assert-RegisteredManagementVersion -Origin $origin -Lab $lab
    Assert-ManagementLabStopped
    $selected = @($manifest.sqlBackups | Where-Object database -CEQ 'Surveillance')
    if ($selected.Count -ne 1) { throw 'This adapter requires exactly one original Surveillance backup.' }
    $backup = $selected[0]
    $artifact = @($manifest.artifacts | Where-Object name -eq $backup.fileName)
    if ($artifact.Count -ne 1) { throw 'Configuration backup artifact missing.' }
    $sourcePath = Assert-PackageLocalPath -Path (Join-Path $package $backup.fileName)
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Existing protected lab workspace required.' }
    $marker = Join-Path $install 'management-restore-consumed.json'
    if (Test-Path -LiteralPath $marker) { throw 'Installation already consumed by restore; reconcile or reset lab.' }

    $guard = [IO.File]::Open($sourcePath,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $connection = New-Object System.Data.SqlClient.SqlConnection
    try {
        if ((Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash -ne $artifact[0].sha256) { throw 'Source backup changed.' }
        $connection.ConnectionString = New-SqlInventoryConnectionString -Server $SqlServer
        $connection.Open()
        $initial = Assert-LabConfigurationDatabase -Connection $connection -SourceSql $manifest.sqlServer -OriginHost $origin.computerName -DestinationHost $destination.computerName -ExpectedSqlName $ExpectedSqlName
        $header = @(Invoke-ManagementSql -Connection $connection -Rows -Path $sourcePath -Text 'RESTORE HEADERONLY FROM DISK = @path;')
        Assert-BackupHeader -Header $header -Database 'Surveillance'
        if ([string]$header[0].BackupSetGUID -ne $backup.backupSetGuid -or $header[0].ServerName -ne $manifest.sqlServer -or
            $header[0].SoftwareVersionMajor -ne $initial.identity.majorVersion) { throw 'Source backup identity or SQL major version differs.' }
        $sourceFiles = @(Invoke-ManagementSql -Connection $connection -Rows -Path $sourcePath -Text 'RESTORE FILELISTONLY FROM DISK = @path WITH FILE = 1;')
        $targetFiles = @(Invoke-ManagementSql -Connection $connection -Rows -Text @'
SELECT CASE type WHEN 0 THEN 'D' WHEN 1 THEN 'L' ELSE '?' END AS type, physical_name AS physicalPath
FROM sys.master_files WHERE database_id = DB_ID(N'Surveillance');
'@)
        $mapping = @(New-ManagementRestoreMapping -SourceFiles $sourceFiles -TargetFiles $targetFiles)
        if ($mapping[0].targetPath -eq $mapping[1].targetPath) { throw 'Duplicate target physical paths.' }
        # Sum the full restored file sizes by drive. Existing files and the
        # recovery checkpoint can consume additional space; this is conservative.
        $requiredByDrive = @{}
        foreach ($entry in $mapping) {
            $targetPath = Assert-PackageLocalPath -Path $entry.targetPath
            $file = Get-Item -LiteralPath $targetPath
            if ($file.PSIsContainer) { throw 'Target SQL file is not regular.' }
            $driveRoot = [IO.Path]::GetPathRoot($targetPath)
            if (-not $requiredByDrive.ContainsKey($driveRoot)) { $requiredByDrive[$driveRoot] = [decimal]0 }
            $requiredByDrive[$driveRoot] += [decimal]$entry.bytes
        }
        foreach ($driveRoot in $requiredByDrive.Keys) {
            $drive = New-Object IO.DriveInfo($driveRoot)
            if ([decimal]$drive.AvailableFreeSpace -lt ($requiredByDrive[$driveRoot] * 1.2)) { throw 'Insufficient aggregate lab disk headroom.' }
        }
        Invoke-ManagementSql -Connection $connection -Path $sourcePath -Text 'RESTORE VERIFYONLY FROM DISK = @path WITH FILE = 1, CHECKSUM, STOP_ON_ERROR;'
        if (-not $PSCmdlet.ShouldProcess("$ExpectedSqlName/Surveillance",'Replace disposable lab configuration after fresh verified backup')) {
            # WhatIf has performed metadata/backup checks only. No restore intent,
            # consumed marker, checkpoint or database mutation has been made.
            if ($WhatIfPreference) {
                return [pscustomobject]@{
                    schemaVersion=1; status='restore-preflight-checks-passed-review-required'; host=$env:COMPUTERNAME
                    sqlServer=$ExpectedSqlName; database='Surveillance'; manifestSha256=$ExpectedManifestHash
                    registeredManagementVersion=$version; mapping=$mapping; productionApproved=$false
                    restorePerformed=$false; backupCheckpointCreated=$false; functionalValidation='not-performed'
                    sqlApplicationBinding='operator-review-required'
                }
            }
            return
        }
        $folder = New-MigrationWorkspace -Root $rootPath
        $checkpointPath = Join-Path $folder 'pre-restore-lab.bak'
        $journal = [pscustomobject]@{
            schemaVersion = 1; host = $env:COMPUTERNAME; status = 'intent-recorded'; productionApproved = $false
            manifestSha256 = $ExpectedManifestHash; installerSha256 = $intent.installerSha256
            originHost = $origin.computerName; destinationHost = $destination.computerName
            registeredManagementVersion = $version; sqlServer = $ExpectedSqlName; database = 'Surveillance'
            targetDatabaseId = $initial.database.databaseId; targetCreateDate = $initial.database.createDate
            mapping = $mapping; atUtc = [DateTime]::UtcNow.ToString('o')
        }
        Write-MigrationJson -Path (Join-Path $folder 'management-restore-intent.json') -Data $journal
        Write-MigrationJson -Path $marker -Data ([pscustomobject]@{ runFolder = $folder; productionApproved = $false; status = 'consumed' })
        try {
            $checkpoint = Invoke-SqlCopyOnlyBackup -Server $SqlServer -ExpectedServerName $ExpectedSqlName -Database 'Surveillance' -Path $checkpointPath
            $checkpointHash = (Get-FileHash -LiteralPath $checkpointPath -Algorithm SHA256).Hash
            Write-MigrationJson -Path (Join-Path $folder 'management-restore-checkpoint.json') -Data ([pscustomobject]@{
                backup = $checkpoint; sha256 = $checkpointHash; productionApproved = $false
            })
            Assert-ManagementLabStopped
            $current = Assert-LabConfigurationDatabase -Connection $connection -SourceSql $manifest.sqlServer -OriginHost $origin.computerName -DestinationHost $destination.computerName -ExpectedSqlName $ExpectedSqlName
            if ($current.database.databaseId -ne $initial.database.databaseId -or $current.database.createDate -ne $initial.database.createDate) { throw 'Target database changed after checkpoint.' }
            $currentFiles = @(Invoke-ManagementSql -Connection $connection -Rows -Text "SELECT CASE type WHEN 0 THEN 'D' WHEN 1 THEN 'L' ELSE '?' END AS type, physical_name AS physicalPath FROM sys.master_files WHERE database_id = DB_ID(N'Surveillance');")
            $currentMapping = @(New-ManagementRestoreMapping -SourceFiles $sourceFiles -TargetFiles $currentFiles)
            if ($currentMapping[0].targetPath -cne $mapping[0].targetPath -or $currentMapping[1].targetPath -cne $mapping[1].targetPath) { throw 'Target file mapping changed.' }
            $moves = @($mapping | ForEach-Object {
                "MOVE N'" + $_.logicalName.Replace("'","''") + "' TO N'" + $_.targetPath.Replace("'","''") + "'"
            }) -join ', '
            # REPLACE is intentionally restricted to the disposable lab's verified
            # Surveillance database. No forced session termination or service changes.
            Invoke-ManagementSql -Connection $connection -Path $sourcePath -Text "RESTORE DATABASE [Surveillance] FROM DISK = @path WITH FILE = 1, REPLACE, CHECKSUM, STOP_ON_ERROR, RECOVERY, $moves;"
            Invoke-ManagementSql -Connection $connection -Text 'DBCC CHECKDB ([Surveillance]) WITH NO_INFOMSGS, ALL_ERRORMSGS;'
            $state = @(Invoke-ManagementSql -Connection $connection -Rows -Text "SELECT state_desc, user_access_desc FROM sys.databases WHERE name = N'Surveillance';")
            if ($state.Count -ne 1 -or $state[0].state_desc -ne 'ONLINE' -or $state[0].user_access_desc -ne 'MULTI_USER') { throw 'Unexpected restored configuration database state.' }
            $report = [pscustomobject]@{
                schemaVersion = 1; host = $env:COMPUTERNAME; status = 'lab-configuration-sql-restored'
                manifestSha256 = $ExpectedManifestHash; checkpointSha256 = $checkpointHash
                sqlServer = $ExpectedSqlName; registeredManagementVersion = $version
                checkDb = 'passed'; servicesRestarted = $false; functionalValidation = 'not-performed'
                productionApproved = $false
            }
            Write-MigrationJson -Path (Join-Path $folder 'management-restore-result.json') -Data $report
            return [pscustomobject]@{ folder = $folder; report = $report }
        }
        catch {
            Write-Warning "Lab restore may have changed SQL. Intent and checkpoint retained at $folder; do not retry or start services blindly."
            throw
        }
    }
    finally { $connection.Dispose(); $guard.Dispose() }
}
Export-ModuleMember -Function Assert-RegisteredManagementVersion, New-ManagementRestoreMapping, Invoke-ManagementRestoreLab
