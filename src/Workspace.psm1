# Responsibility: isolate each run and persist JSON reports without overwriting prior runs.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function New-MigrationWorkspace {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root)

    $null = New-Item -ItemType Directory -Path $Root -Force
    $rootPath = (Resolve-Path -LiteralPath $Root).ProviderPath
    $name = '{0}-{1}' -f ([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')), ([Guid]::NewGuid().ToString('N'))
    $folder = Join-Path $rootPath $name
    $null = New-Item -ItemType Directory -Path $folder -ErrorAction Stop
    return $folder
}

function Write-MigrationJson {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$Data
    )

    # Write in the same directory, then rename. Never replace an existing report.
    $temporary = "$Path.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        $json = ConvertTo-Json -InputObject $Data -Depth 20
        $encoding = New-Object System.Text.UTF8Encoding($false)
        $bytes = $encoding.GetBytes($json)
        $stream = [IO.File]::Open($temporary,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
        try {
            $stream.Write($bytes,0,$bytes.Length)
            $stream.Flush($true)
        }
        finally { $stream.Dispose() }
        [System.IO.File]::Move($temporary, $Path)
    }
    finally {
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force
        }
    }
}

Export-ModuleMember -Function New-MigrationWorkspace, Write-MigrationJson
