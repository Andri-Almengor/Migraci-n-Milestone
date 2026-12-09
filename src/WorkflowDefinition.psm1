# Responsibility: define stable workflow steps and dependencies.
# Production steps remain blocked until certified execution adapters exist.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-MigrationWorkflowDefinition {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Migrate','MigrateAndUpgrade','Swap','SwapAndUpgrade')][string]$Operation)

    $steps = @(
        @{ id = 'inventory'; title = 'Review source and destination inventories'; hostRole = 'Both'; kind = 'review'; checkpoint = 'P0' }
        @{ id = 'compatibility'; title = 'Review exact versions, installers and official compatibility'; hostRole = 'Both'; kind = 'review'; checkpoint = $null }
        @{ id = 'backup'; title = 'Review verified SQL backup package and history protection plan'; hostRole = 'Origin'; kind = 'review'; checkpoint = 'P1' }
        @{ id = 'lab-restore'; title = 'Review isolated SQL restore and CHECKDB evidence'; hostRole = 'Lab'; kind = 'review'; checkpoint = $null }
        @{ id = 'destination-preparation'; title = 'Review destination comparison, license and cutover prerequisites'; hostRole = 'Destination'; kind = 'review'; checkpoint = $null }
        @{ id = 'install-original'; title = 'Install matching original version with supported configuration'; hostRole = 'Destination'; kind = 'production'; checkpoint = $null }
        @{ id = 'restore-config'; title = 'Restore XProtect configuration using supported procedure'; hostRole = 'Destination'; kind = 'production'; checkpoint = $null }
        @{ id = 'validate-original'; title = 'Validate management, recorders, permissions and live/history'; hostRole = 'Both'; kind = 'production'; checkpoint = 'P2' }
    )
    if ($Operation -in @('MigrateAndUpgrade','SwapAndUpgrade')) {
        $steps += @(
            @{ id = 'pre-upgrade-backup'; title = 'Create and validate new backup before upgrade'; hostRole = 'Destination'; kind = 'production'; checkpoint = $null }
            @{ id = 'upgrade'; title = 'Upgrade by verified path and validate all components'; hostRole = 'Both'; kind = 'production'; checkpoint = 'P3' }
        )
    }
    if ($Operation -in @('Swap','SwapAndUpgrade')) {
        $steps += @(
            @{ id = 'prepare-origin-recorder'; title = 'Prepare A as recorder after validated management cutover'; hostRole = 'Origin'; kind = 'production'; checkpoint = $null }
            @{ id = 'preserve-history'; title = 'Verify historical media access and camera transition'; hostRole = 'Both'; kind = 'production'; checkpoint = $null }
            @{ id = 'retire-destination-recorder'; title = 'Retire B recorder only after validated history strategy'; hostRole = 'Destination'; kind = 'production'; checkpoint = 'P4' }
        )
    }
    $steps += @{ id = 'final-validation'; title = 'Validate full system and document recovery readiness'; hostRole = 'Both'; kind = 'production'; checkpoint = $null }

    $previous = $null
    foreach ($entry in $steps) {
        [pscustomobject]@{
            id = $entry.id; title = $entry.title; hostRole = $entry.hostRole
            kind = $entry.kind; checkpoint = $entry.checkpoint
            dependsOn = @($previous | Where-Object { $_ })
        }
        $previous = $entry.id
    }
}

Export-ModuleMember -Function Get-MigrationWorkflowDefinition
