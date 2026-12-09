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
