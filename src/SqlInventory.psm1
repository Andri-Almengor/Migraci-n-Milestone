# Responsibility: collect SQL metadata through fixed SELECT statements only.
# Operator supplies the actual endpoint; local instance discovery is not proof of VMS binding.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-SqlInventoryConnectionString {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Server)

    if ([string]::IsNullOrWhiteSpace($Server)) { throw 'SQL endpoint required.' }
    $builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $builder['Data Source'] = $Server
    $builder['Initial Catalog'] = 'master'
    $builder['Integrated Security'] = $true
    $builder['Encrypt'] = $true
    $builder['TrustServerCertificate'] = $false
    $builder['Connect Timeout'] = 10
    $builder['Pooling'] = $false
    $builder['Application Name'] = 'DMS XProtect Migration Inventory'
    return $builder.get_ConnectionString()
}

function Invoke-SqlMetadataSelect {
    param([System.Data.SqlClient.SqlConnection]$Connection, [string]$Query)

    $command = $Connection.CreateCommand()
    $command.CommandText = $Query
    $command.CommandTimeout = 30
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

function Get-SqlMigrationInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Server)

    $connection = New-Object System.Data.SqlClient.SqlConnection
    try {
        $connection.ConnectionString = New-SqlInventoryConnectionString -Server $Server
        $connection.Open()
        $instance = @(Invoke-SqlMetadataSelect $connection @'
SELECT CAST(SERVERPROPERTY('ServerName') AS nvarchar(256)) AS serverName,
       CAST(SERVERPROPERTY('MachineName') AS nvarchar(256)) AS machineName,
       CAST(SERVERPROPERTY('InstanceName') AS nvarchar(256)) AS instanceName,
       CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)) AS productVersion,
       CAST(SERVERPROPERTY('ProductLevel') AS nvarchar(128)) AS productLevel,
       CAST(SERVERPROPERTY('Edition') AS nvarchar(128)) AS edition,
       CAST(SERVERPROPERTY('IsIntegratedSecurityOnly') AS int) AS windowsAuthenticationOnly,
       CAST(SERVERPROPERTY('Collation') AS nvarchar(128)) AS collation,
       HAS_PERMS_BY_NAME(NULL, NULL, 'VIEW ANY DATABASE') AS canViewAnyDatabase,
       HAS_PERMS_BY_NAME(NULL, NULL, 'VIEW ANY DEFINITION') AS canViewAnyDefinition
'@)
        $databases = @(Invoke-SqlMetadataSelect $connection @'
SELECT name, state_desc AS state, recovery_model_desc AS recoveryModel,
       compatibility_level AS compatibilityLevel, collation_name AS collation,
       is_read_only AS isReadOnly, is_encrypted AS isEncrypted
FROM sys.databases WHERE database_id > 4 ORDER BY name
'@)
        $files = @(Invoke-SqlMetadataSelect $connection @'
SELECT DB_NAME(database_id) AS databaseName, name AS logicalName,
       type_desc AS fileType, physical_name AS physicalPath,
       CAST(size AS bigint) * 8192 AS allocatedBytes
FROM sys.master_files WHERE database_id > 4 ORDER BY database_id, file_id
'@)
        # SQL visibility is permission-dependent. Never label a missing database as nonexistent.
        [pscustomobject]@{
            status = 'observed'
            requestedEndpoint = $Server
            binding = 'operator-supplied-unverified'
            instance = $instance
            databases = $databases
            files = $files
            visibility = 'permission-dependent'
            configurationDatabaseCandidates = @($databases | Where-Object { $_.name -match '^Surveillance' } | ForEach-Object { $_.name })
        }
    }
    finally { $connection.Dispose() }
}

Export-ModuleMember -Function Get-SqlMigrationInventory, New-SqlInventoryConnectionString
