# Responsibility: combine independent observations into an additive schema-1 profile.
# Missing endpoints, failed authentication, and limited visibility remain explicit.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'SqlInventory.psm1')
Import-Module (Join-Path $PSScriptRoot 'XProtectInventory.psm1')

function Invoke-AdvancedProbe {
    param([string]$Name, [scriptblock]$Action, [bool]$Selected)
    if (-not $Selected) {
        return [pscustomobject]@{ name = $Name; status = 'not-requested'; data = $null; error = $null }
    }
    try {
        [pscustomobject]@{ name = $Name; status = 'observed'; data = (& $Action); error = $null }
    }
    catch {
        # Never persist remote response bodies, credentials or raw exception messages.
        [pscustomobject]@{ name = $Name; status = 'error'; data = $null; error = $_.Exception.GetType().FullName }
    }
}

function Add-AdvancedMigrationInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Profile,
        [string]$SqlServer,
        [uri]$Gateway,
        [securestring]$Token
    )

    if ($Gateway -and -not $Token) { throw 'Gateway access requires a token.' }
    $advanced = @(
        Invoke-AdvancedProbe -Name 'sqlMetadata' -Selected (-not [string]::IsNullOrWhiteSpace($SqlServer)) -Action {
            Get-SqlMigrationInventory -Server $SqlServer
        }
        Invoke-AdvancedProbe -Name 'xprotectConfiguration' -Selected ($null -ne $Gateway) -Action {
            Get-XProtectConfigurationInventory -Gateway $Gateway -Token $Token
        }
    )
    $Profile | Add-Member -NotePropertyName advancedProbes -NotePropertyValue $advanced -Force
    $Profile | Add-Member -NotePropertyName advancedStatus -NotePropertyValue 'unverified' -Force
    if (@($advanced | Where-Object status -ne 'observed').Count -gt 0) {
        $Profile.status = 'partial'
    }
    return $Profile
}

Export-ModuleMember -Function Add-AdvancedMigrationInventory
