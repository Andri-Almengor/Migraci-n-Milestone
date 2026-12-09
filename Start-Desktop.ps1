# Entry point: start the WPF desktop shell. No elevation or policy bypass.
[CmdletBinding()]
param([switch]$SmokeTest,[switch]$InteractionTest)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSEdition -ne 'Desktop' -or
    -not [Environment]::Is64BitProcess -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    throw 'Use Windows PowerShell 5.1, 64-bit, with -STA.'
}
Import-Module (Join-Path $PSScriptRoot 'src/ui/Desktop.psm1') -ErrorAction Stop
Start-MigrationDesktop -Root $PSScriptRoot -SmokeTest:$SmokeTest -InteractionTest:$InteractionTest
