# Responsibility: capture synthetic test diagnostics without weakening assertions.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$diagnostics = Join-Path $root 'ci-diagnostics'
$null = New-Item -ItemType Directory -Path $diagnostics -Force
$log = Join-Path $diagnostics 'unit-tests.txt'
Start-Transcript -Path $log -Force | Out-Null
try {
    Write-Host "PowerShell $($PSVersionTable.PSVersion); 64-bit=$([Environment]::Is64BitProcess)"
    & (Join-Path $PSScriptRoot 'Run-Tests.ps1')
    Write-Host 'All synthetic test phases completed.'
}
catch {
    Write-Host "FAILED: $($_.Exception.Message)"
    Write-Host $_.InvocationInfo.PositionMessage
    Write-Host $_.ScriptStackTrace
    throw
}
finally { Stop-Transcript | Out-Null }
