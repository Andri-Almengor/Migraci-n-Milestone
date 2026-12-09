# Responsibility: ask a verified vendor EXE to generate its own Arguments.xml.
# Laboratory only. No --quiet, license, installation, XML editing or upgrade.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1')
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')

function New-InstallerDiscoveryArgument {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)
    if ($Folder -notmatch '^[A-Za-z]:\\' -or $Folder -match '["\r\n]' -or $Folder.EndsWith('\')) {
        throw 'Expected safe absolute non-root Windows directory.'
    }
    return ('--generateargsfile="' + $Folder + '"')
}

function Invoke-LabInstallerDiscovery {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact='High')]
    param(
        [Parameter(Mandatory)][string]$Installer,
        [Parameter(Mandatory)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ExpectedSha256,
        [Parameter(Mandatory)][string]$OriginHost,
        [Parameter(Mandatory)][string]$DestinationHost,
        [Parameter(Mandatory)][string]$Root
    )
    if ($OriginHost -eq $DestinationHost -or $env:COMPUTERNAME -in @($OriginHost,$DestinationHost)) { throw 'Use a separate isolated laboratory host.' }
    $services = @(Get-CimInstance Win32_Service | Where-Object {
        $_.Name -match 'Milestone|XProtect|VideoOS' -or $_.DisplayName -match 'Milestone|XProtect|VideoOS'
    })
    if ($services.Count) { throw 'Existing XProtect services found; discovery blocked.' }
    $path = Assert-PackageLocalPath -Path $Installer
    if ([IO.Path]::GetExtension($path) -ne '.exe') { throw 'Vendor EXE required.' }
    $evidence = Get-InstallerEvidence -Path $path
    if ($evidence.signatureStatus -ne 'Valid' -or $evidence.sha256 -ne $ExpectedSha256 -or
        $evidence.signer -notmatch '(?i)Milestone Systems') { throw 'Installer signature, publisher or trusted hash mismatch.' }
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Protected existing lab root required.' }
    if (-not $PSCmdlet.ShouldProcess($path,'Run vendor argument-file discovery on isolated laboratory host')) { return }

    $folder = New-MigrationWorkspace -Root $rootPath
    $generated = Join-Path $folder 'generated'
    $null = New-Item -ItemType Directory -Path $generated
    $argument = New-InstallerDiscoveryArgument -Folder $generated
    # Record intent before execution. A missing result requires human reconciliation.
    Write-MigrationJson -Path (Join-Path $folder 'installer-discovery-intent.json') -Data ([pscustomobject]@{
        schemaVersion = 1; host = $env:COMPUTERNAME; originHost = $OriginHost; destinationHost = $DestinationHost; installerSha256 = $evidence.sha256
        action = 'generateargsfile'; status = 'intent-recorded'; productionApproved = $false
    })
    # Keep an open read handle to deny modifications/deletion while starting the EXE.
    $guard = [IO.File]::Open($path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $ExpectedSha256) { throw 'Installer changed before execution.' }
        $process = Start-Process -FilePath $path -ArgumentList $argument -WorkingDirectory $generated -Wait -PassThru
        try { $exit = $process.ExitCode }
        finally { $process.Dispose() }
    }
    finally { $guard.Dispose() }
    $xmlPath = Join-Path $generated 'Arguments.xml'
    $success = $false
    $xmlHash = $null
    if ($exit -eq 0 -and (Test-Path -LiteralPath $xmlPath -PathType Leaf)) {
        $xmlFile = Get-Item -LiteralPath (Assert-PackageLocalPath -Path $xmlPath)
        if ($xmlFile.Length -gt 0 -and $xmlFile.Length -le 10MB) {
            $settings = New-Object System.Xml.XmlReaderSettings
            $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $settings.MaxCharactersInDocument = 10000000
            $reader = [System.Xml.XmlReader]::Create($xmlFile.FullName,$settings)
            try {
                $document = New-Object System.Xml.XmlDocument
                $document.XmlResolver = $null
                $document.Load($reader)
                $success = $document.DocumentElement.LocalName -eq 'CommandLineArguments'
            }
            finally { $reader.Dispose() }
            if ($success) { $xmlHash = (Get-FileHash -LiteralPath $xmlFile.FullName -Algorithm SHA256).Hash }
        }
    }
    $report = [pscustomobject]@{
        schemaVersion = 1; host = $env:COMPUTERNAME; originHost = $OriginHost; destinationHost = $DestinationHost; installerSha256 = $evidence.sha256
        exitCode = $exit; argumentsSha256 = $xmlHash
        status = if ($success) { 'arguments-generated-review-required' } else { 'recovery-required' }
        installationPerformed = 'not-requested'; productionApproved = $false
    }
    Write-MigrationJson -Path (Join-Path $folder 'installer-discovery-result.json') -Data $report
    [pscustomobject]@{ folder = $folder; report = $report }
}
Export-ModuleMember -Function New-InstallerDiscoveryArgument, Invoke-LabInstallerDiscovery
