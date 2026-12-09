# Responsibility: create fresh full COPY_ONLY SQL backups and verify their headers
# and checksums. No database restoration, overwrite, service changes or log truncation.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'SqlInventory.psm1')

function New-BackupSqlConnection {
    param([string]$Server)
    $connection = New-Object System.Data.SqlClient.SqlConnection
    $connection.ConnectionString = New-SqlInventoryConnectionString -Server $Server
    try {
        $connection.Open()
        return $connection
    }
    catch {
        $connection.Dispose()
        throw
    }
}

function New-BackupCommand {
    param($Connection, [string]$Text, [string]$Database, [string]$Path, [int]$TimeoutSeconds = 3600)
    $command = $Connection.CreateCommand()
    $command.CommandText = $Text
    $command.CommandTimeout = $TimeoutSeconds
    if ($Database) {
        $command.Parameters.Add('@database', [System.Data.SqlDbType]::NVarChar, 128).Value = $Database
    }
    if ($Path) {
        $command.Parameters.Add('@path', [System.Data.SqlDbType]::NVarChar, 4000).Value = $Path
    }
    return $command
}

function Invoke-BackupSqlRows {
    param($Connection, [string]$Text, [string]$Database, [string]$Path)
    $command = New-BackupCommand -Connection $Connection -Text $Text -Database $Database -Path $Path
    try {
        $reader = $command.ExecuteReader()
        try {
            while ($reader.Read()) {
                $row = [ordered]@{}
                for ($i = 0; $i -lt $reader.FieldCount; $i++) {
                    $row[$reader.GetName($i)] = if ($reader.IsDBNull($i)) { $null } else { $reader.GetValue($i) }
                }
                [pscustomobject]$row
            }
        }
        finally { $reader.Dispose() }
    }
    finally { $command.Dispose() }
}

function Assert-LocalBackupSqlHost {
    param($Connection)
    $rows = @(Invoke-BackupSqlRows -Connection $Connection -Text @'
SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) AS serverName,
       CAST(SERVERPROPERTY('ComputerNamePhysicalNetBIOS') AS nvarchar(128)) AS physicalHost,
       CAST(SERVERPROPERTY('IsClustered') AS int) AS isClustered,
       CAST(SERVERPROPERTY('IsHadrEnabled') AS int) AS isHadrEnabled
'@)
    if ($rows.Count -ne 1 -or $rows[0].physicalHost -ne $env:COMPUTERNAME -or
        $rows[0].isClustered -ne 0 -or $rows[0].isHadrEnabled -ne 0) {
        throw 'Phase 03 requires SQL on this Windows host, without failover cluster or enabled HADR. Run on the actual standalone SQL host.'
    }
    return $rows[0]
}

function Assert-BackupHeader {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Header, [Parameter(Mandatory)][string]$Database)
    $rows = @($Header)
    if ($rows.Count -ne 1) { throw 'Expected exactly one backup set.' }
    $row = $rows[0]
    if ($row.DatabaseName -cne $Database -or $row.BackupType -ne 1 -or
        $row.Position -ne 1 -or -not $row.IsCopyOnly -or
        -not $row.HasBackupChecksums -or $row.IsDamaged) {
        throw 'Backup header did not meet the required full copy-only checksum contract.'
    }
}

function Get-SqlBackupSelection {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Server)
    $connection = New-BackupSqlConnection -Server $Server
    try {
        $identity = Assert-LocalBackupSqlHost -Connection $connection
        $databases = @(Invoke-BackupSqlRows -Connection $connection -Text @'
SELECT name, state_desc AS state, is_encrypted AS isEncrypted
FROM sys.databases
WHERE database_id > 4 AND source_database_id IS NULL
ORDER BY name
'@)
        [pscustomobject]@{ serverName = $identity.serverName; physicalHost = $identity.physicalHost; databases = $databases }
    }
    finally { $connection.Dispose() }
}

function Invoke-SqlCopyOnlyBackup {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Server,
        [Parameter(Mandatory)][string]$ExpectedServerName,
        [Parameter(Mandatory)][ValidateLength(1,128)][string]$Database,
        [Parameter(Mandatory)][string]$Path
    )
    if ($Path -notmatch '^[A-Za-z]:\\' -or [IO.Path]::GetExtension($Path) -ne '.bak' -or
        (Test-Path -LiteralPath $Path)) {
        throw 'Backup requires a fresh local absolute .bak file.'
    }
    $connection = New-BackupSqlConnection -Server $Server
    try {
        $identity = Assert-LocalBackupSqlHost -Connection $connection
        if ($identity.serverName -ne $ExpectedServerName) { throw 'SQL instance changed after approval.' }
        $rows = @(Invoke-BackupSqlRows -Connection $connection -Database $Database -Text @'
SELECT name, state_desc AS state, is_encrypted AS isEncrypted
FROM sys.databases
WHERE name = @database AND database_id > 4 AND source_database_id IS NULL
'@)
        if ($rows.Count -ne 1 -or $rows[0].name -cne $Database -or $rows[0].state -ne 'ONLINE') {
            throw 'Select an exact, visible, online user database name.'
        }
        # TDE requires separately protected certificates/keys; do not create a
        # misleading portable backup until that workflow is implemented.
        if ($rows[0].isEncrypted) { throw 'Encrypted SQL database requires a separate validated key migration procedure.' }
        if (Test-Path -LiteralPath $Path) { throw 'Backup path already exists.' }

        $command = New-BackupCommand -Connection $connection -Database $Database -Path $Path -Text @'
BACKUP DATABASE @database TO DISK = @path
WITH COPY_ONLY, CHECKSUM, STOP_ON_ERROR, NOFORMAT, NOINIT;
'@
        try { $null = $command.ExecuteNonQuery() }
        finally { $command.Dispose() }

        $header = @(Invoke-BackupSqlRows -Connection $connection -Path $Path -Text 'RESTORE HEADERONLY FROM DISK = @path;')
        Assert-BackupHeader -Header $header -Database $Database
        $command = New-BackupCommand -Connection $connection -Path $Path -Text 'RESTORE VERIFYONLY FROM DISK = @path WITH FILE = 1, CHECKSUM, STOP_ON_ERROR;'
        try { $null = $command.ExecuteNonQuery() }
        finally { $command.Dispose() }

        $file = Get-Item -LiteralPath $Path -ErrorAction Stop
        if ($file.PSIsContainer -or $file.Length -le 0) { throw 'SQL backup file unavailable or empty.' }
        [pscustomobject]@{
            database = $Database
            serverName = $identity.serverName
            fileName = $file.Name
            verification = 'sql-verifyonly-checksum-passed'
            copyOnly = $true
            backupSetGuid = [string]$header[0].BackupSetGUID
            backupFinishDate = $header[0].BackupFinishDate
            actualRestoreTest = 'not-performed'
        }
    }
    finally { $connection.Dispose() }
}

Export-ModuleMember -Function Get-SqlBackupSelection, Invoke-SqlCopyOnlyBackup, Assert-BackupHeader
