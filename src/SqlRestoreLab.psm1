# Responsibility: restore backups only on a dedicated, empty standalone lab SQL
# instance. No REPLACE, deletion, production promotion or service changes.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'SqlInventory.psm1')
Import-Module (Join-Path $PSScriptRoot 'SqlBackup.psm1')
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')

function ConvertTo-SqlUnicodeLiteral {
    param([string]$Value)
    return "N'" + $Value.Replace("'", "''") + "'"
}

function New-LabFileMapping {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Files, [Parameter(Mandatory)][string]$Folder)
    if ($Files.Count -lt 2 -or $Files.Count -gt 256) { throw 'Unexpected SQL file count.' }
    $seen = @{}
    $index = 0
    $dataCount = 0
    $logCount = 0
    foreach ($file in $Files) {
        if ([string]::IsNullOrWhiteSpace($file.LogicalName) -or $seen.ContainsKey([string]$file.LogicalName) -or
            $file.Type -notin @('D','L') -or $file.Size -le 0 -or -not $file.IsPresent) {
            throw 'Unsupported or invalid SQL file metadata.'
        }
        $seen[[string]$file.LogicalName] = $true
        $index++
        if ($file.Type -eq 'D') { $dataCount++; $extension = if ($dataCount -eq 1) { 'mdf' } else { 'ndf' } }
        else { $logCount++; $extension = 'ldf' }
        $path = Join-Path $Folder ('file-{0:D4}.{1}' -f $index,$extension)
        if (Test-Path -LiteralPath $path) { throw 'Destination SQL file exists.' }
        [pscustomobject]@{ logicalName = [string]$file.LogicalName; targetPath = $path; bytes = [decimal]$file.Size; type = $file.Type }
    }
    if ($dataCount -eq 0 -or $logCount -eq 0) { throw 'Data and log files required.' }
}

function Invoke-LabSql {
    param($Connection, [string]$Text, [string]$BackupPath, [switch]$Rows)
    $command = $Connection.CreateCommand()
    $command.CommandText = $Text
    $command.CommandTimeout = 3600
    if ($BackupPath) { $command.Parameters.Add('@path',[System.Data.SqlDbType]::NVarChar,4000).Value = $BackupPath }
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

function Assert-LabSqlHost {
    param($Connection, [string]$OriginHost, [string]$DestinationHost, [string]$SourceSqlServer)
    $identity = @(Invoke-LabSql -Connection $Connection -Rows -Text @'
SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) AS serverName,
       CAST(SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS nvarchar(128)) AS physicalHost,
       CAST(SERVERPROPERTY('IsClustered') AS int) AS isClustered,
       CAST(SERVERPROPERTY('IsHadrEnabled') AS int) AS isHadrEnabled,
       IS_SRVROLEMEMBER('sysadmin') AS isSysadmin
'@)
    if ($identity.Count -ne 1 -or $identity[0].physicalHost -ne $env:COMPUTERNAME -or
        $identity[0].physicalHost -in @($OriginHost,$DestinationHost) -or
        $identity[0].serverName -eq $SourceSqlServer -or $identity[0].isClustered -ne 0 -or
        $identity[0].isHadrEnabled -ne 0 -or $identity[0].isSysadmin -ne 1) {
        throw 'Separate local standalone laboratory SQL host with sysadmin required.'
    }
    $services = @(Get-CimInstance Win32_Service | Where-Object {
        $_.Name -match 'Milestone|XProtect|VideoOS' -or $_.DisplayName -match 'Milestone|XProtect|VideoOS'
    })
    if ($services.Count -gt 0) { throw 'XProtect services exist; laboratory restore blocked.' }
    $databases = @(Invoke-LabSql -Connection $Connection -Rows -Text 'SELECT name FROM sys.databases WHERE database_id > 4;')
    if ($databases.Count -ne 0) { throw 'Laboratory instance must have no user databases.' }
    return $identity[0]
}

function Invoke-LabRestoreRehearsal {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$PackageFolder,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedManifestHash,
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][string]$SqlServer,
        [Parameter(Mandatory)][string]$Root
    )
    $packagePath = Assert-PackageLocalPath -Path $PackageFolder
    $null = Test-MigrationBackupPackage -Folder $packagePath
    $manifestPath = Join-Path $packagePath 'manifest.json'
    if ((Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash -ne $ExpectedManifestHash) {
        throw 'Manifest differs from trusted source hash.'
    }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($manifest.originHost -eq $Destination.computerName -or $Destination.operatorRole -ne 'Destination') { throw 'Distinct destination profile required.' }
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Pre-create restricted local laboratory directory.' }
    $connection = New-Object System.Data.SqlClient.SqlConnection
    $connection.ConnectionString = New-SqlInventoryConnectionString -Server $SqlServer
    try {
        $connection.Open()
        $identity = Assert-LabSqlHost -Connection $connection -OriginHost $manifest.originHost -DestinationHost $Destination.computerName -SourceSqlServer $manifest.sqlServer
        if (-not $PSCmdlet.ShouldProcess($identity.serverName,'Create laboratory databases and run DBCC CHECKDB')) { return }
        $folder = New-MigrationWorkspace -Root $rootPath
        $runId = [guid]::NewGuid().ToString('N')
        $results = @()
        $index = 0
        try {
            foreach ($backup in @($manifest.sqlBackups)) {
                $index++
                $path = Join-Path $packagePath $backup.fileName
                $artifact = @($manifest.artifacts | Where-Object name -eq $backup.fileName)
                if ($artifact.Count -ne 1 -or (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $artifact[0].sha256) { throw 'Backup hash changed.' }
                $header = @(Invoke-LabSql -Connection $connection -Rows -BackupPath $path -Text 'RESTORE HEADERONLY FROM DISK = @path;')
                Assert-BackupHeader -Header $header -Database $backup.database
                if (-not $backup.PSObject.Properties['backupSetGuid'] -or
                    [string]$header[0].BackupSetGUID -ne $backup.backupSetGuid -or
                    $header[0].ServerName -ne $manifest.sqlServer) { throw 'Backup identity differs from manifest.' }
                $files = @(Invoke-LabSql -Connection $connection -Rows -BackupPath $path -Text 'RESTORE FILELISTONLY FROM DISK = @path WITH FILE = 1;')
                $dbFolder = Join-Path $folder ('db-{0:D4}' -f $index)
                $null = New-Item -ItemType Directory -Path $dbFolder -ErrorAction Stop
                $mapping = @(New-LabFileMapping -Files $files -Folder $dbFolder)
                $required = [decimal]0
                foreach ($entry in $mapping) { $required += $entry.bytes }
                $drive = New-Object IO.DriveInfo([IO.Path]::GetPathRoot($dbFolder))
                if ([decimal]$drive.AvailableFreeSpace -lt ($required * 1.2)) { throw 'Insufficient disk space with 20 percent headroom.' }
                $moves = @($mapping | ForEach-Object { 'MOVE ' + (ConvertTo-SqlUnicodeLiteral $_.logicalName) + ' TO ' + (ConvertTo-SqlUnicodeLiteral $_.targetPath) }) -join ', '
                $database = 'DMS_LAB_' + $runId + ('_{0:D4}' -f $index)
                $dbLiteral = ConvertTo-SqlUnicodeLiteral $database
                $existing = @(Invoke-LabSql -Connection $connection -Rows -Text "SELECT name FROM sys.databases WHERE name = $dbLiteral;")
                if ($existing.Count -ne 0) { throw 'Generated database already exists.' }
                Invoke-LabSql -Connection $connection -BackupPath $path -Text "RESTORE VERIFYONLY FROM DISK = @path WITH FILE = 1, CHECKSUM, STOP_ON_ERROR, $moves;"
                Invoke-LabSql -Connection $connection -BackupPath $path -Text "RESTORE DATABASE [$database] FROM DISK = @path WITH FILE = 1, CHECKSUM, STOP_ON_ERROR, RECOVERY, RESTRICTED_USER, $moves;"
                Invoke-LabSql -Connection $connection -Text "DBCC CHECKDB ([$database]) WITH NO_INFOMSGS, ALL_ERRORMSGS;"
                $state = @(Invoke-LabSql -Connection $connection -Rows -Text "SELECT state_desc, user_access_desc FROM sys.databases WHERE name = $dbLiteral;")
                if ($state.Count -ne 1 -or $state[0].state_desc -ne 'ONLINE' -or $state[0].user_access_desc -ne 'RESTRICTED_USER') { throw 'Unexpected restored database state.' }
                $results += [pscustomobject]@{ originalDatabase = $backup.database; laboratoryDatabase = $database; fileMapping = $mapping; checkDb = 'passed'; status = 'restored-restricted' }
            }
            $report = [pscustomobject]@{
                schemaVersion = 1; status = 'laboratory-sql-checks-passed'; laboratoryServer = $identity.serverName
                manifestSha256 = $ExpectedManifestHash; databases = $results; productionApproved = $false
                xprotectFunctionalTest = 'not-performed'
            }
            Write-MigrationJson -Path (Join-Path $folder 'lab-restore-report.json') -Data $report
            return $report
        }
        catch {
            Write-MigrationJson -Path (Join-Path $folder 'lab-restore-failure.json') -Data ([pscustomobject]@{
                status = 'recovery-required'; completed = $results; runId = $runId; errorType = $_.Exception.GetType().FullName; productionApproved = $false
            })
            Write-Warning "Retained laboratory artifacts at $folder. Review SQL manually; no automatic DROP."
            throw
        }
    }
    finally { $connection.Dispose() }
}
Export-ModuleMember -Function New-LabFileMapping, Invoke-LabRestoreRehearsal
