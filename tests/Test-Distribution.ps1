# Responsibility: test the actual portable and installed payload on a disposable CI
# Windows runner. No Milestone, SQL, real license or migration execution.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$zip = Join-Path $OutputDirectory 'DMS-XProtect-Migration-Manager-preview.zip'
$installer = Join-Path $OutputDirectory 'DMS-XProtect-Migration-Manager-preview-setup.exe'
foreach ($path in @($zip,$installer)) {
    $expected = ((Get-Content -LiteralPath "$path.sha256" -Raw).Trim() -split '\s+')[0]
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $expected) { throw 'Distribution hash mismatch.' }
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ('DMS-distribution-' + [guid]::NewGuid().ToString('N'))
$portable = Join-Path $testRoot 'portable'
$installed = Join-Path $testRoot 'installed preview'
$workspace = Join-Path $testRoot 'external workspace'
$null = New-Item -ItemType Directory -Path $portable,$workspace
$powerShell = Join-Path $PSHOME 'powershell.exe'

function Test-Entrypoints {
    param([string]$Folder)
    & (Join-Path $root 'build/Test-PortablePayload.ps1') -Folder $Folder
    & $powerShell -NoProfile -STA -File (Join-Path $Folder 'Start-Desktop.ps1') -SmokeTest
    if ($LASTEXITCODE -ne 0) { throw 'Packaged WPF load failed.' }
    # Verify all CLI imports by explicitly requesting a no-effects module-load check.
    & $powerShell -NoProfile -File (Join-Path $Folder 'Start-Migration.ps1') -Mode SelfTest
    if ($LASTEXITCODE -ne 0) { throw 'Packaged CLI imports failed.' }
}

try {
    Expand-Archive -LiteralPath $zip -DestinationPath $portable
    Test-Entrypoints $portable
    $sentinel = Join-Path $workspace 'keep.txt'
    [IO.File]::WriteAllText($sentinel,'external workspace must survive uninstall')
    $p = Start-Process -FilePath $installer -ArgumentList @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/SP-',('/DIR="' + $installed + '"')) -Wait -PassThru
    if ($p.ExitCode -ne 0) { throw "Preview install failed: $($p.ExitCode)" }
    # Inno adds uninstall files; validate exact build payload via a separate copy.
    $manifest = Get-Content -LiteralPath (Join-Path $installed 'payload-manifest.json') -Raw | ConvertFrom-Json
    foreach ($item in @($manifest.files)) {
        $actual = Join-Path $installed $item.path
        if ((Get-FileHash -LiteralPath $actual -Algorithm SHA256).Hash -ne $item.sha256) { throw 'Installed file differs.' }
    }
    if ((Get-FileHash -LiteralPath (Join-Path $installed 'payload-manifest.json') -Algorithm SHA256).Hash -ne
        (Get-FileHash -LiteralPath (Join-Path $portable 'payload-manifest.json') -Algorithm SHA256).Hash) { throw 'Installed manifest differs.' }
    & $powerShell -NoProfile -STA -File (Join-Path $installed 'Start-Desktop.ps1') -SmokeTest
    if ($LASTEXITCODE -ne 0) { throw 'Installed WPF load failed.' }
    & $powerShell -NoProfile -File (Join-Path $installed 'Start-Migration.ps1') -Mode SelfTest
    if ($LASTEXITCODE -ne 0) { throw 'Installed CLI imports failed.' }
    $uninstall = @(Get-ChildItem -LiteralPath $installed -File -Filter 'unins*.exe')
    if ($uninstall.Count -ne 1) { throw 'Expected one preview uninstaller.' }
    $p = Start-Process -FilePath $uninstall[0].FullName -ArgumentList '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART' -Wait -PassThru
    if ($p.ExitCode -ne 0 -or (Test-Path -LiteralPath (Join-Path $installed 'Start-Migration.ps1')) -or
        -not (Test-Path -LiteralPath $sentinel)) { throw 'Uninstall verification failed.' }
    Write-Output 'Portable and installed entry points and external workspace preservation passed.'
}
finally {
    # Only remove disposable test root; never use this test on a customer host.
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot -Recurse -Force }
}
