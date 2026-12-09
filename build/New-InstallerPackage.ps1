# Responsibility: compile an Inno Setup installer from the allowlisted portable ZIP.
# Use an already installed, trusted Inno Setup 6 compiler. Do not fetch tools here.
[CmdletBinding()]
param([string]$OutputDirectory,[string]$Compiler)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $root 'artifacts' }
$output = (Resolve-Path -LiteralPath $OutputDirectory).ProviderPath
$zip = Join-Path $output 'DMS-XProtect-Migration-Manager-preview.zip'
$hashPath = "$zip.sha256"
$expected = ((Get-Content -LiteralPath $hashPath -Raw).Trim() -split '\s+')[0]
if ($expected -notmatch '\A[A-Fa-f0-9]{64}\z' -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $expected) { throw 'Portable ZIP hash mismatch.' }
if (-not $Compiler) {
    $command = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    if ($command) { $Compiler = $command.Source }
    else { $Compiler = Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Inno Setup 6\ISCC.exe' }
}
$compilerFile = Get-Item -LiteralPath $Compiler -ErrorAction Stop
if ($compilerFile.PSIsContainer -or $compilerFile.Name -ine 'ISCC.exe') { throw 'Select the installed Inno Setup ISCC.exe compiler.' }
$compilerPath = $compilerFile.FullName
Write-Host "Inno Setup compiler version: $($compilerFile.VersionInfo.FileVersion)"
$installer = Join-Path $output 'DMS-XProtect-Migration-Manager-preview-setup.exe'
if ((Test-Path -LiteralPath $installer) -or (Test-Path -LiteralPath "$installer.sha256")) { throw 'Installer output already exists.' }
$stage = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
try {
    $null = New-Item -ItemType Directory -Path $stage
    Expand-Archive -LiteralPath $zip -DestinationPath $stage
    & (Join-Path $PSScriptRoot 'Test-PortablePayload.ps1') -Folder $stage
    & $compilerPath "/DPayloadDir=$stage" "/DBuildOutput=$output" (Join-Path $PSScriptRoot 'Installer.iss')
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $installer -PathType Leaf)) { throw 'Inno Setup build failed.' }
    $hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
    [IO.File]::WriteAllText("$installer.sha256","$hash  $([IO.Path]::GetFileName($installer))")
    Write-Output $installer
}
finally { if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force } }
