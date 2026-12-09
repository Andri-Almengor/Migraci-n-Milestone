# Responsibility: persist immutable workflow revisions and enforce a fail-closed
# state machine. A workflow is a coordinator record, not production authorization.
# The only writes are local JSON state and a lock file. No commands are dispatched.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'WorkflowDefinition.psm1')
Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1')
Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1')

function Get-WorkflowRevisionPath {
    param([string]$Folder, [int]$Revision)
    Join-Path $Folder ('revision-{0:D8}.json' -f $Revision)
}

function Assert-WorkflowRegularFile {
    param([string]$Path)
    $file = Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw 'Expected a regular workflow file.'
    }
}

function Invoke-WithWorkflowLock {
    param([string]$Folder, [scriptblock]$CriticalSection, $Context)
    $path = Join-Path $Folder 'workflow.lock'
    if (Test-Path -LiteralPath $path) { Assert-WorkflowRegularFile $path }
    # OS-held exclusive handle releases if the process exits or Windows reboots.
    # Keep the lock file to avoid deleting/recreating its identity between writers.
    $lock = [IO.File]::Open($path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    # Pass explicit data to the callback. Do not shadow the transition's Action
    # parameter with a scriptblock in the dynamic parent scope.
    try { & $CriticalSection $Folder $Context }
    finally { $lock.Dispose() }
}

function Read-WorkflowRevisionChain {
    param([string]$Folder)
    $files = @(Get-ChildItem -LiteralPath $Folder -File -Force -Filter 'revision-*.json' | Sort-Object Name)
    if ($files.Count -lt 1) { throw 'No committed workflow revision found.' }
    $previousHash = $null
    $previous = $null
    for ($index = 0; $index -lt $files.Count; $index++) {
        $file = $files[$index]
        Assert-WorkflowRegularFile $file.FullName
        if ($file.FullName -ne (Get-WorkflowRevisionPath $Folder $index) -or $file.Length -gt 2MB) {
            throw 'Workflow revisions are missing or invalid.'
        }
        $state = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($state.schemaVersion -ne 1 -or $state.revision -ne $index -or
            $state.previousSha256 -ne $previousHash -or $state.productionApproved -ne $false -or
            $state.coordinatorHost -ne $env:COMPUTERNAME -or
            $state.mode -notin @('Preparation','Simulation')) {
            throw 'Invalid workflow chain or coordinator host.'
        }
        if ($null -ne $previous -and ($state.workflowId -ne $previous.workflowId -or
            $state.mode -ne $previous.mode -or $state.operation -ne $previous.operation -or
            $state.planSha256 -ne $previous.planSha256 -or $state.originHost -ne $previous.originHost -or
            $state.destinationHost -ne $previous.destinationHost)) {
            throw 'Workflow identity changed between revisions.'
        }
        if ($state.event.action -isnot [string] -or
            ($index -eq 0 -and $state.event.action -cne 'created') -or
            ($index -gt 0 -and $state.event.action -notin @('Begin','Approve','Fail','Reconcile','RecoverInterrupted'))) {
            throw 'Invalid workflow event action.'
        }
        $definitions = @(Get-MigrationWorkflowDefinition -Operation $state.operation)
        if (@($state.steps).Count -ne $definitions.Count) { throw 'Workflow definition mismatch.' }
        $incomplete = $false
        for ($i = 0; $i -lt $definitions.Count; $i++) {
            $step = $state.steps[$i]
            $definition = $definitions[$i]
            if ($step.id -ne $definition.id -or $step.kind -ne $definition.kind -or
                $step.status -notin @('pending','awaiting-manual','running','reviewed','simulated','recovery-required','blocked')) {
                throw 'Invalid workflow step.'
            }
            if (($state.mode -eq 'Preparation' -and $step.status -in @('running','simulated')) -or
                ($state.mode -eq 'Simulation' -and $step.status -eq 'reviewed') -or
                ($state.mode -eq 'Preparation' -and $definition.kind -eq 'production' -and $step.status -ne 'blocked')) {
                throw 'Invalid step status for workflow mode.'
            }
            $complete = $step.status -in @('reviewed','simulated')
            if ($incomplete -and $step.status -notin @('pending','blocked')) { throw 'Dependency violation in workflow state.' }
            if (-not $complete) { $incomplete = $true }
        }
        $previous = $state
        $previousHash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    }
    return [pscustomobject]@{ state = $previous; sha256 = $previousHash }
}

function New-MigrationWorkflow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$PlanPath,
        [Parameter(Mandatory)][ValidateSet('Preparation','Simulation')][string]$Mode
    )
    $planFile = Assert-PackageLocalPath -Path $PlanPath
    Assert-WorkflowRegularFile $planFile
    $planHash = (Get-FileHash -LiteralPath $planFile -Algorithm SHA256).Hash
    $plan = Get-Content -LiteralPath $planFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ((Get-FileHash -LiteralPath $planFile -Algorithm SHA256).Hash -ne $planHash -or
        $plan.schemaVersion -ne 1 -or $plan.status -ne 'blocked-planning-only' -or
        $plan.executionAllowed -ne $false -or [string]::IsNullOrWhiteSpace($plan.origin) -or
        [string]::IsNullOrWhiteSpace($plan.destination) -or $plan.origin -eq $plan.destination) {
        throw 'Stable blocked migration plan with distinct hosts required.'
    }
    $definitions = @(Get-MigrationWorkflowDefinition -Operation $plan.operation)
    $rootPath = Assert-PackageLocalPath -Path $Root
    if (-not (Test-Path -LiteralPath $rootPath -PathType Container)) { throw 'Pre-create a protected local workflow root.' }
    $folder = New-MigrationWorkspace -Root $rootPath
    $state = [pscustomobject]@{
        schemaVersion = 1; workflowId = [guid]::NewGuid().ToString('N')
        revision = 0; previousSha256 = $null; mode = $Mode; operation = $plan.operation
        coordinatorHost = $env:COMPUTERNAME; originHost = $plan.origin; destinationHost = $plan.destination
        planSha256 = $planHash; productionApproved = $false
        steps = @($definitions | ForEach-Object {
            [pscustomobject]@{
                id = $_.id; kind = $_.kind
                status = if ($Mode -eq 'Preparation' -and $_.kind -eq 'production') { 'blocked' } else { 'pending' }
                attempts = 0; evidenceSha256 = $null
            }
        })
        event = [pscustomobject]@{ action = 'created'; stepId = $null; atUtc = [DateTime]::UtcNow.ToString('o'); evidenceSha256 = $null }
    }
    Invoke-WithWorkflowLock -Folder $folder -Context $state -CriticalSection {
        param($lockedFolder,$initialState)
        Write-MigrationJson -Path (Get-WorkflowRevisionPath $lockedFolder 0) -Data $initialState
    }
    return [pscustomobject]@{ folder = $folder; state = $state }
}

function Get-MigrationWorkflow {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder)
    $local = Assert-PackageLocalPath -Path $Folder
    Invoke-WithWorkflowLock -Folder $local -CriticalSection {
        param($lockedFolder,$unusedContext)
        (Read-WorkflowRevisionChain $lockedFolder).state
    }
}

function Update-MigrationWorkflow {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Folder,
        [Parameter(Mandatory)][ValidateRange(0,99999998)][int]$ExpectedRevision,
        [Parameter(Mandatory)][string]$StepId,
        [Parameter(Mandatory)][ValidateSet('Begin','Approve','Fail','Reconcile','RecoverInterrupted')][string]$Action,
        [ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$EvidenceSha256
    )
    $local = Assert-PackageLocalPath -Path $Folder
    $request = [pscustomobject]@{
        revision = $ExpectedRevision; stepId = $StepId; action = [string]$Action; evidenceSha256 = $EvidenceSha256
    }
    Invoke-WithWorkflowLock -Folder $local -Context $request -CriticalSection {
        param($lockedFolder,$transition)
        $head = Read-WorkflowRevisionChain $lockedFolder
        $state = $head.state
        if ($state.revision -ne $transition.revision) { throw 'Workflow changed; reload before taking action.' }
        $steps = @($state.steps)
        $next = @($steps | Where-Object { $_.status -notin @('reviewed','simulated') } | Select-Object -First 1)
        if ($next.Count -ne 1 -or $next[0].id -ne $transition.stepId) { throw 'Only the next incomplete step may change.' }
        $step = $next[0]
        if ($step.status -eq 'blocked') { throw 'Production adapter unavailable; workflow remains blocked.' }
        $definition = @(Get-MigrationWorkflowDefinition -Operation $state.operation | Where-Object id -eq $transition.stepId)[0]
        foreach ($dependency in @($definition.dependsOn)) {
            if (@($steps | Where-Object { $_.id -eq $dependency -and $_.status -in @('reviewed','simulated') }).Count -ne 1) {
                throw 'Prerequisite step incomplete.'
            }
        }
        # Review evidence is operator attestation, not a verified external action.
        # Simulation is deliberately unable to create real approval or checkpoint proof.
        switch ($transition.action) {
            'Begin' {
                if ($step.status -ne 'pending') { throw 'Step must be pending.' }
                $step.status = if ($state.mode -eq 'Simulation') { 'running' } else { 'awaiting-manual' }
                $step.attempts++
            }
            'Approve' {
                if ($state.mode -eq 'Preparation') {
                    if ($step.status -ne 'awaiting-manual' -or -not $transition.evidenceSha256) { throw 'Manual review and evidence hash required.' }
                    $step.status = 'reviewed'
                    $step.evidenceSha256 = $transition.evidenceSha256.ToUpperInvariant()
                }
                else {
                    if ($step.status -ne 'running') { throw 'Simulation must be running.' }
                    $step.status = 'simulated'
                }
            }
            'Fail' {
                if ($step.status -notin @('running','awaiting-manual')) { throw 'No active step to mark failed.' }
                $step.status = 'recovery-required'
            }
            'RecoverInterrupted' {
                if ($step.status -ne 'running') { throw 'No interrupted simulated operation.' }
                $step.status = 'recovery-required'
            }
            'Reconcile' {
                if ($step.status -ne 'recovery-required' -or ($state.mode -eq 'Preparation' -and -not $transition.evidenceSha256)) {
                    throw 'Recovery review and evidence required before resetting.'
                }
                $step.status = 'pending'
                $step.evidenceSha256 = $null
            }
            default { throw 'Unknown transition action.' }
        }
        $state.revision++
        $state.previousSha256 = $head.sha256
        $state.event = [pscustomobject]@{
            action = $transition.action; stepId = $transition.stepId; atUtc = [DateTime]::UtcNow.ToString('o')
            evidenceSha256 = if ($state.mode -eq 'Preparation' -and $transition.evidenceSha256) { $transition.evidenceSha256.ToUpperInvariant() } else { $null }
        }
        Write-MigrationJson -Path (Get-WorkflowRevisionPath $lockedFolder $state.revision) -Data $state
        return $state
    }
}

function Get-MigrationWorkflowSummary {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$State)
    $definitions = @(Get-MigrationWorkflowDefinition -Operation $State.operation)
    $rows = @(
        foreach ($definition in $definitions) {
            $step = @($State.steps | Where-Object id -eq $definition.id)[0]
            [pscustomobject]@{
                id = $step.id; title = $definition.title; hostRole = $definition.hostRole
                status = $step.status; attempts = $step.attempts; checkpoint = $definition.checkpoint
            }
        }
    )
    $next = @($rows | Where-Object status -notin @('reviewed','simulated') | Select-Object -First 1)
    [pscustomobject]@{
        workflowId = $State.workflowId; revision = $State.revision; mode = $State.mode
        status = if ($next.Count -eq 0) { 'simulation-complete' } elseif ($next[0].status -eq 'running') { 'reconciliation-required-on-resume' } else { $next[0].status }
        nextStep = if ($next.Count) { $next[0] } else { $null }
        steps = $rows; productionApproved = $false
    }
}

Export-ModuleMember -Function New-MigrationWorkflow, Get-MigrationWorkflow, Update-MigrationWorkflow, Get-MigrationWorkflowSummary
