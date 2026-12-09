# Dependency-free unit checks. No real XProtect server, SQL connection or installer is required.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
Import-Module (Join-Path $root 'src/Planning.psm1')
Import-Module (Join-Path $root 'src/Workspace.psm1')

function Assert-True {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Assert-Throws {
    param([scriptblock]$Action, [string]$Message)
    $threw = $false
    try { & $Action | Out-Null } catch { $threw = $true }
    Assert-True $threw $Message
}

$origin = [pscustomobject]@{ schemaVersion = 1; computerName = 'LAB-A'; operatorRole = 'Origin'; detectedRoles = @('ManagementServer'); status = 'collected'; probes = @() }
$destination = [pscustomobject]@{ schemaVersion = 1; computerName = 'LAB-B'; operatorRole = 'Destination'; detectedRoles = @('RecordingServer'); status = 'collected'; probes = @() }
$installer = [pscustomobject]@{ signatureStatus = 'Valid'; sha256 = 'fixture'; compatibility = 'unverified' }

$plan = New-MigrationPlan -Origin $origin -Destination $destination -Operation SwapAndUpgrade -SourceInstaller $installer -TargetInstaller $installer
Assert-True (-not $plan.executionAllowed) 'Planning must never allow execution.'
Assert-True ($plan.status -eq 'blocked-planning-only') 'Plan must be blocked.'
Assert-True (@($plan.stages | Where-Object description -match 'Upgrade').Count -gt 0) 'Upgrade stage missing.'
Assert-True (@($plan.stages | Where-Object description -match 'Retire destination').Count -eq 1) 'Recording preservation gate missing.'
Assert-Throws { New-MigrationPlan -Origin $origin -Destination $destination -Operation MigrateAndUpgrade -SourceInstaller $installer } 'Upgrade requires target installer.'

$destination.computerName = 'lab-a'
Assert-Throws { New-MigrationPlan -Origin $origin -Destination $destination -Operation Migrate -SourceInstaller $installer } 'Same host must be rejected.'
$destination.computerName = 'LAB-B'
$destination.status = 'partial'
$partial = New-MigrationPlan -Origin $origin -Destination $destination -Operation Migrate -SourceInstaller $installer
Assert-True ($partial.blockers -contains 'One or both inventories are partial.') 'Partial inventory blocker missing.'
Assert-True (@($partial.stages | Where-Object description -match '^Upgrade').Count -eq 0) 'Unexpected upgrade stage.'

$temp = Join-Path ([System.IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
try {
    $a = New-MigrationWorkspace -Root $temp
    $b = New-MigrationWorkspace -Root $temp
    Assert-True ($a -ne $b) 'Run directories must be unique.'
    $path = Join-Path $a 'inventory-origin.json'
    Write-MigrationJson -Path $path -Data $origin
    $profile = Read-MigrationProfile -Path $path -Role Origin
    Assert-True ($profile.computerName -eq 'LAB-A') 'JSON round trip failed.'
    Assert-Throws { Write-MigrationJson -Path $path -Data $destination } 'Existing reports must not be overwritten.'
    Assert-Throws { Read-MigrationProfile -Path $path -Role Destination } 'Wrong role must be rejected.'
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'All foundation assertions passed.'

# Phase 02: test boundaries without touching SQL, network, or real credentials.
Import-Module (Join-Path $root 'src/SqlInventory.psm1')
Import-Module (Join-Path $root 'src/XProtectInventory.psm1')
Import-Module (Join-Path $root 'src/AdvancedInventory.psm1')
$connectionString = New-SqlInventoryConnectionString -Server 'LAB\SQL'
$builder = New-Object System.Data.SqlClient.SqlConnectionStringBuilder($connectionString)
Assert-True ($builder.IntegratedSecurity -and $builder.Encrypt -and -not $builder.TrustServerCertificate) 'SQL secure defaults missing.'
Assert-True ($builder.DataSource -eq 'LAB\SQL') 'Incorrect SQL endpoint.'
$base = Get-XProtectApiBase -Gateway 'https://lab.example:443/'
Assert-True ($base -eq 'https://lab.example/api/rest/v1') 'Wrong API base.'
Assert-Throws { Get-XProtectApiBase -Gateway 'http://lab.example' } 'HTTP must be rejected.'
Assert-Throws { Get-XProtectApiBase -Gateway 'https://user:pass@lab.example' } 'URI credentials must be rejected.'
Assert-Throws { Get-XProtectApiBase -Gateway 'https://lab.example/?token=example' } 'URI query must be rejected.'
$fixture = [pscustomobject]@{ id = 'sample-id'; name = 'LAB camera'; enabled = $true; password = 'never-export'; address = 'https://user:password@lab.example'; nested = @{ secret = 'never-export' } }
$item = ConvertTo-XProtectInventoryItem -Item $fixture -Kind camera
Assert-True ($item.enabled -and $item.name -eq 'LAB camera') 'Metadata projection failed.'
Assert-True (-not $item.PSObject.Properties['password'] -and -not $item.PSObject.Properties['address'] -and -not $item.PSObject.Properties['nested']) 'Sensitive or unexpected fields leaked.'
$advancedProfile = Add-AdvancedMigrationInventory -Profile $origin
Assert-True ($advancedProfile.status -eq 'partial') 'Missing advanced evidence must remain partial.'
Assert-True (@($advancedProfile.advancedProbes | Where-Object status -eq 'not-requested').Count -eq 2) 'Skipped probe status incorrect.'
Write-Host 'All advanced inventory assertions passed.'

# Phase 03: verify package invariants without a live SQL instance or real backups.
Import-Module (Join-Path $root 'src/SqlBackup.psm1')
Import-Module (Join-Path $root 'src/BackupPackage.psm1')
$header = [pscustomobject]@{
    DatabaseName = 'LAB'; BackupType = 1; Position = 1; IsCopyOnly = $true
    HasBackupChecksums = $true; IsDamaged = $false
}
Assert-BackupHeader -Header @($header) -Database 'LAB'
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'OTHER' } 'Unexpected database must be rejected.'
$header.IsCopyOnly = $false
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'LAB' } 'Non-copy-only backup must be rejected.'
$header.IsCopyOnly = $true
$header.HasBackupChecksums = $false
Assert-Throws { Assert-BackupHeader -Header @($header) -Database 'LAB' } 'Missing backup checksum must be rejected.'

$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $temp
    Write-MigrationJson -Path (Join-Path $temp 'origin-profile.json') -Data $origin
    [IO.File]::WriteAllText((Join-Path $temp 'configuration.cnf'), 'synthetic-config')
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'synthetic-backup')
    $artifacts = @(
        Get-PackageArtifact -Folder $temp -Name 'origin-profile.json' -Kind 'origin-profile'
        Get-PackageArtifact -Folder $temp -Name 'configuration.cnf' -Kind 'milestone-manual-configuration'
        Get-PackageArtifact -Folder $temp -Name 'database-0001.bak' -Kind 'sql-full-copy-only'
    )
    $manifest = [pscustomobject]@{
        schemaVersion = 1; status = 'artifacts-created'; restoreApproved = $false
        originHost = $origin.computerName; sqlServer = 'LABSQL'
        artifacts = $artifacts
        sqlBackups = @([pscustomobject]@{ database = 'LAB'; serverName = 'LABSQL'; fileName = 'database-0001.bak'; verification = 'sql-verifyonly-checksum-passed'; copyOnly = $true })
    }
    Write-MigrationJson -Path (Join-Path $temp 'manifest.json') -Data $manifest
    $verified = Test-MigrationBackupPackage -Folder $temp
    Assert-True ($verified.status -eq 'hashes-verified' -and -not $verified.restoreApproved) 'Valid fixture must not approve restore.'
    Assert-Throws { Get-PackageArtifact -Folder $temp -Name '../secret' -Kind 'test' } 'Traversal must be rejected.'
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'tampered-backup')
    Assert-Throws { Test-MigrationBackupPackage -Folder $temp } 'Tampered artifact must fail.'
    [IO.File]::WriteAllText((Join-Path $temp 'database-0001.bak'), 'synthetic-backup')
    [IO.File]::WriteAllText((Join-Path $temp 'extra.txt'), 'unexpected')
    Assert-Throws { Test-MigrationBackupPackage -Folder $temp } 'Unexpected file must fail.'
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'All backup package assertions passed.'

# Phase 04: pure destination comparisons and generated file mappings.
Import-Module (Join-Path $root 'src/DestinationPreparation.psm1')
Import-Module (Join-Path $root 'src/SqlRestoreLab.psm1')
$origin.probes = @([pscustomobject]@{ name = 'products'; status = 'ok'; data = @([pscustomobject]@{ DisplayName = 'XProtect Management Server'; DisplayVersion = '24.2.0' }) })
$destination.probes = @([pscustomobject]@{ name = 'products'; status = 'ok'; data = @([pscustomobject]@{ DisplayName = 'XProtect Recording Server'; DisplayVersion = '24.2.0' }) })
$verification = [pscustomobject]@{ status = 'hashes-verified'; originHost = $origin.computerName }
$prep = New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verification
Assert-True (-not $prep.executionAllowed) 'Destination preparation must not authorize execution.'
Assert-True (@($prep.productComparison | Where-Object comparison -eq 'destination-only-preserve-until-reviewed').Count -eq 1) 'Existing recorder must be preserved.'
$verification.originHost = 'OTHER'
Assert-Throws { New-DestinationPreparation -Origin $origin -Destination $destination -Installer $installer -PackageVerification $verification } 'Wrong package origin must be rejected.'
$files = @(
    [pscustomobject]@{ LogicalName = 'data'; Type = 'D'; Size = 1024; IsPresent = $true },
    [pscustomobject]@{ LogicalName = 'log'; Type = 'L'; Size = 512; IsPresent = $true }
)
$temp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
$mapping = @(New-LabFileMapping -Files $files -Folder $temp)
Assert-True ($mapping.Count -eq 2 -and $mapping[0].targetPath.EndsWith('.mdf') -and $mapping[1].targetPath.EndsWith('.ldf')) 'Expected unique data/log paths.'
$files[1].Type = 'S'
Assert-Throws { New-LabFileMapping -Files $files -Folder $temp } 'Unsupported storage type must fail.'
$files[1].Type = 'L'
$files[1].LogicalName = 'data'
Assert-Throws { New-LabFileMapping -Files $files -Folder $temp } 'Duplicate logical names must fail.'
Write-Host 'All destination and laboratory restore planning assertions passed.'
