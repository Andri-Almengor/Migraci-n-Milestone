# Responsibility: verify the complete portable payload against its build manifest.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Folder)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$base = (Resolve-Path -LiteralPath $Folder).ProviderPath.TrimEnd('\')
$manifestPath = Join-Path $base 'payload-manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.schemaVersion -ne 1 -or $manifest.channel -ne 'preview' -or $manifest.productionApproved -ne $false) {
    throw 'Unexpected portable manifest.'
}
$seen = @{}
foreach ($item in @($manifest.files)) {
    $relative = [string]$item.path
    if ($relative -notmatch '\A[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*\z' -or
        @($relative.Split('/') | Where-Object { $_ -in @('.','..') }).Count -or
        $relative -eq 'payload-manifest.json' -or $seen.ContainsKey($relative) -or
        $relative -match '(?i)\.(bak|cnf|lic|pfx|p12|exe|msi|iso|zip|trn|mdf|ldf)$') { throw 'Invalid portable path.' }
    $file = Get-Item -LiteralPath (Join-Path $base $relative) -Force
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $file.Length -ne $item.bytes -or (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $item.sha256) {
        throw "Portable file differs: $relative"
    }
    $seen[$relative] = $true
}
foreach ($required in @('Start-Desktop.ps1','Start-Migration.ps1','Start-IntegrationReview.ps1','Start-RoleCutover.ps1','Start-UpgradeReview.ps1','Start-LabAcceptance.ps1','Start-AssistedMigration.ps1','src/RoleCutover.psm1','src/ui/MainWindow.xaml','src/LabCoordinator.psm1','config/compatibility/catalog.json')) {
    if (-not $seen.ContainsKey($required)) { throw "Missing required payload: $required" }
}
foreach ($file in @(Get-ChildItem -LiteralPath $base -Recurse -Force)) {
    if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected reparse point.' }
    if ($file.PSIsContainer) { continue }
    $relative = $file.FullName.Substring($base.Length+1).Replace('\','/')
    if ($relative -ne 'payload-manifest.json' -and -not $seen.ContainsKey($relative)) { throw "Unexpected payload file: $relative" }
}
Write-Output "Portable payload verified: $($seen.Count) files. Integrity only, not authenticity."
