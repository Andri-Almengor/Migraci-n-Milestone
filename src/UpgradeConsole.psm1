# Responsibility: collect operator-supplied release/environment/installer evidence.
# No automatic installation or execution of installer options.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'UpgradeCompatibility.psm1')
Import-Module (Join-Path $PSScriptRoot 'Planning.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')

function Read-OptionalYear {
    param([string]$Prompt)
    $answer = Read-Host $Prompt
    if (-not $answer) { return 0 }
    if ($answer -notmatch '\A20[0-9]{2}\z') { throw 'Invalid year.' }
    return [int]$answer
}

function Start-UpgradeAssessmentConsole {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Workspace)
    $catalog = Read-UpgradeCatalog
    $edition = Read-Host 'Edicion exacta (ej. Professional+, Corporate, Expert)'
    $source = Read-Host 'Version original (ej. 2024 R2)'
    $target = Read-Host 'Version objetivo (ej. 2026 R2)'
    $route = Find-DocumentedUpgradeRoute -Catalog $catalog -Edition $edition -Source $source -Target $target
    $required = if ($route.releases.Count) { @($route.releases) } else { @(@($source,$target) | Select-Object -Unique) }
    $installers = @(foreach ($release in $required) {
        $path = Read-Host "Ruta instalador $release (Enter para omitir)"
        if ($path) { [pscustomobject]@{ release = $release; evidence = (Get-InstallerEvidence -Path $path) } }
    })
    $windows = Read-OptionalYear 'Windows Server destino (ano, Enter si desconocido)'
    $sql = Read-OptionalYear 'SQL Server destino (ano, Enter si desconocido)'
    $runtimeInput = Read-Host 'Versiones principales .NET Runtime instaladas, separadas por coma (Enter si desconocido)'
    $runtimes = @(if ($runtimeInput) {
        foreach ($value in $runtimeInput.Split(',')) {
            if ($value.Trim() -notmatch '\A[0-9]{1,2}\z') { throw 'Invalid runtime major version.' }
            [int]$value.Trim()
        }
    })
    $report = New-UpgradeAssessment -Catalog $catalog -Edition $edition -Source $source -Target $target -Installers $installers -WindowsServerYear $windows -SqlServerYear $sql -DotNetMajors $runtimes
    $folder = New-MigrationWorkspace -Root $Workspace
    $output = Join-Path $folder 'upgrade-assessment.json'
    Write-MigrationJson -Path $output -Data $report
    Write-Host "Resultado: $output"
    Write-Host "Ruta: $($report.route.status)"
    $report.blockers | ForEach-Object { Write-Host "- $_" }
}
Export-ModuleMember -Function Start-UpgradeAssessmentConsole
