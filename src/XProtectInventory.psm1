# Responsibility: read an explicitly selected HTTPS XProtect API Gateway.
# Fixed GET routes, allowlisted output, no redirects or credential persistence.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-XProtectApiBase {
    [CmdletBinding()]
    param([Parameter(Mandatory)][uri]$Gateway)

    if (-not $Gateway.IsAbsoluteUri -or $Gateway.Scheme -ne 'https' -or
        $Gateway.UserInfo -or $Gateway.Query -or $Gateway.Fragment -or
        $Gateway.AbsolutePath -notin @('/', '/api/rest/v1', '/api/rest/v1/')) {
        throw 'Provide an HTTPS Gateway origin or /api/rest/v1 URL without credentials, query or fragment.'
    }
    return ($Gateway.GetLeftPart([System.UriPartial]::Authority) + '/api/rest/v1')
}

function ConvertTo-XProtectInventoryItem {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Item, [Parameter(Mandatory)][string]$Kind)

    $result = [ordered]@{ kind = $Kind }
    # Only explicitly approved scalar metadata; never serialize full API objects.
    foreach ($name in @('id','name','displayName','enabled','address','hostname','hostName','port','version','productVersion','productName','path','retentionTime','retentionTimeInDays','maxSize','recordingEnabled')) {
        $property = $Item.PSObject.Properties[$name]
        if ($property -and ($property.Value -is [bool] -or $property.Value -is [ValueType] -or $property.Value -is [string])) {
            # Addresses and paths containing URL credentials are not needed in reports.
            if ($property.Value -is [string] -and ($property.Value -match '://[^/]*@|(?i)(password|token|secret)=')) { continue }
            $result[$name] = $property.Value
        }
    }
    if (-not $result.Contains('id')) { throw 'API object lacks an ID.' }
    return [pscustomobject]$result
}

function Get-XProtectCollection {
    param([string]$Base, [string]$Route, [hashtable]$Headers)

    $response = Invoke-RestMethod -Method Get -Uri ($Base + $Route) -Headers $Headers -MaximumRedirection 0 -TimeoutSec 30 -ErrorAction Stop
    return @(ConvertFrom-XProtectCollectionResponse -Response $response)
}

function ConvertFrom-XProtectCollectionResponse {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Response)
    if (-not $Response.PSObject.Properties['data'] -or $null -eq $Response.data) {
        throw 'Unexpected Configuration API response.'
    }
    # Do not silently follow unknown pagination URLs or send the token to other hosts.
    if ($response.PSObject.Properties['next'] -or $response.PSObject.Properties['nextLink'] -or $response.PSObject.Properties['pagination']) {
        throw 'Pagination requires a validated version-specific adapter.'
    }
    if ($Response.data -isnot [array]) { throw 'Expected API collection array.' }
    foreach ($item in $Response.data) {
        if ($null -eq $item) { throw 'Unexpected null collection item.' }
        $item
    }
}

function Get-XProtectConfigurationInventory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][uri]$Gateway,
        [Parameter(Mandatory)][securestring]$Token
    )

    $base = Get-XProtectApiBase -Gateway $Gateway
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Token)
    $headers = @{}
    try {
        $headers.Authorization = 'Bearer ' + [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
        $sites = @(Get-XProtectCollection $base '/sites' $headers | ForEach-Object {
            ConvertTo-XProtectInventoryItem -Item $_ -Kind 'site'
        })
        $recorders = @(Get-XProtectCollection $base '/recordingServers?disabled' $headers | ForEach-Object {
            ConvertTo-XProtectInventoryItem -Item $_ -Kind 'recordingServer'
        })
        $topology = @(foreach ($recorder in $recorders) {
            $id = [guid]::Empty
            if (-not [guid]::TryParse([string]$recorder.id, [ref]$id)) { throw 'Unexpected recorder ID.' }
            $prefix = '/recordingServers/' + $id.ToString()
            $hardware = @(Get-XProtectCollection $base ($prefix + '/hardware?disabled') $headers | ForEach-Object {
                ConvertTo-XProtectInventoryItem -Item $_ -Kind 'hardware'
            })
            $storage = @(Get-XProtectCollection $base ($prefix + '/storages') $headers | ForEach-Object {
                ConvertTo-XProtectInventoryItem -Item $_ -Kind 'storage'
            })
            $devices = @(foreach ($unit in $hardware) {
                $hardwareId = [guid]::Empty
                if (-not [guid]::TryParse([string]$unit.id, [ref]$hardwareId)) { throw 'Unexpected hardware ID.' }
                $cameras = @(Get-XProtectCollection $base ('/hardware/' + $hardwareId.ToString() + '/cameras?disabled') $headers | ForEach-Object {
                    ConvertTo-XProtectInventoryItem -Item $_ -Kind 'camera'
                })
                [pscustomobject]@{ hardware = $unit; cameras = $cameras; cameraCount = $cameras.Count }
            })
            [pscustomobject]@{ recorder = $recorder; storage = $storage; hardware = $devices; hardwareCount = $hardware.Count }
        })
        [pscustomobject]@{
            status = 'observed'
            gateway = $base
            visibility = 'permission-and-version-dependent'
            sites = $sites
            recorders = $topology
            recorderCount = $recorders.Count
            completeness = 'unverified'
        }
    }
    finally {
        $headers.Clear()
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
    }
}

# Read-only contract discovery for the documented MoveHardware REST task.
# Never invoke POST, even for discovering parameters.
function ConvertFrom-XProtectMoveCapability {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Response,[Parameter(Mandatory)][guid]$HardwareId,[Parameter(Mandatory)][guid]$SourceRecorder,[Parameter(Mandatory)][guid]$TargetRecorder)
    if ($HardwareId -eq [guid]::Empty -or $SourceRecorder -eq [guid]::Empty -or $TargetRecorder -eq [guid]::Empty -or $SourceRecorder -eq $TargetRecorder) { throw 'Invalid move identities.' }
    if (-not $Response.PSObject.Properties['data'] -or -not $Response.data -or -not $Response.data.PSObject.Properties['relations']) { throw 'Hardware identity not confirmed.' }
    $relations = $Response.data.relations
    if (-not $relations.PSObject.Properties['self'] -or -not $relations.PSObject.Properties['parent'] -or
        $relations.self.type -cne 'hardware' -or [guid]$relations.self.id -ne $HardwareId -or
        $relations.parent.type -cne 'recordingServers' -or [guid]$relations.parent.id -ne $SourceRecorder) { throw 'Hardware ownership differs from expected source.' }
    if (-not $Response.PSObject.Properties['tasks'] -or $Response.tasks -isnot [array]) { throw 'Task list missing or unexpected.' }
    $matches = @($Response.tasks | Where-Object { $_ -and $_.PSObject.Properties['id'] -and $_.id -ceq 'MoveHardware' })
    if ($matches.Count -gt 1) { throw 'Duplicate MoveHardware task identifiers.' }
    [pscustomobject]@{
        hardwareId=$HardwareId.ToString(); sourceRecorder=$SourceRecorder.ToString(); targetRecorder=$TargetRecorder.ToString()
        taskAdvertised=($matches.Count -eq 1)
        documentedTask='MoveHardware'; documentedParameter='destinationRecordingServer'
        documentedTargetReference=('recordingServers/' + $TargetRecorder.ToString())
        parameterSchemaVerified=$false; executionAllowed=$false
    }
}

function Get-XProtectMoveCapability {
    [CmdletBinding()]
    param([Parameter(Mandatory)][uri]$Gateway,[Parameter(Mandatory)][securestring]$Token,
        [Parameter(Mandatory)][guid]$HardwareId,[Parameter(Mandatory)][guid]$SourceRecorder,[Parameter(Mandatory)][guid]$TargetRecorder)
    $base = Get-XProtectApiBase -Gateway $Gateway
    if ($Token.Length -eq 0) { throw 'Token required.' }
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Token)
    $headers = @{}
    try {
        $headers.Authorization = 'Bearer ' + [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
        try {
            $response = Invoke-RestMethod -Method Get -Uri ($base + '/hardware/' + $HardwareId.ToString() + '?tasks') -Headers $headers -MaximumRedirection 0 -TimeoutSec 30 -ErrorAction Stop
            ConvertFrom-XProtectMoveCapability -Response $response -HardwareId $HardwareId -SourceRecorder $SourceRecorder -TargetRecorder $TargetRecorder
        }
        catch { throw 'Hardware task discovery failed or identity not confirmed. Check authorized lab Gateway, permission, version and API shape.' }
    }
    finally { $headers.Clear(); [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

# Candidate request builder and strict response contracts. There is deliberately
# no live POST transport until the exact release and storage behavior are certified.
function New-XProtectMoveRequest {
    [CmdletBinding()]
    param([Parameter(Mandatory)][guid]$HardwareId,[Parameter(Mandatory)][guid]$SourceRecorder,[Parameter(Mandatory)][guid]$TargetRecorder)
    if ($HardwareId -eq [guid]::Empty -or $SourceRecorder -eq [guid]::Empty -or $TargetRecorder -eq [guid]::Empty -or $SourceRecorder -eq $TargetRecorder) { throw 'Distinct nonempty move identities required.' }
    [pscustomobject]@{
        method='POST'; route=('/hardware/' + $HardwareId.ToString() + '?task=MoveHardware')
        body=[pscustomobject]@{ destinationRecordingServer=[pscustomobject]@{ type='recordingServers'; id=$TargetRecorder.ToString() } }
        hardwareId=$HardwareId.ToString(); sourceRecorder=$SourceRecorder.ToString(); targetRecorder=$TargetRecorder.ToString()
        schemaVerified=$false; executionAllowed=$false
    }
}

function ConvertFrom-XProtectMoveReceipt {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Response)
    if ($Response.PSObject.Properties['error'] -or -not $Response.PSObject.Properties['result'] -or -not $Response.result) { throw 'Missing successful task receipt.' }
    $result = $Response.result
    if (-not $result.PSObject.Properties['path'] -or -not $result.path -or $result.path.type -cne 'tasks' -or
        [string]$result.path.id -cnotmatch '\A[0-9]{1,20}\z' -or $result.state -cnotin @('Idle','InProgress','Success','Error')) { throw 'Unexpected task receipt; never resubmit.' }
    [pscustomobject]@{ taskId=[string]$result.path.id; state=[string]$result.state; completionVerified=$false; executionAllowed=$false }
}

function ConvertFrom-XProtectMoveTask {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Response,[Parameter(Mandatory)][string]$TaskId,[Parameter(Mandatory)][guid]$SiteId)
    if ($TaskId -cnotmatch '\A[0-9]{1,20}\z' -or $SiteId -eq [guid]::Empty -or $Response.PSObject.Properties['error'] -or -not $Response.PSObject.Properties['data'] -or -not $Response.data) { throw 'Invalid task observation.' }
    $data=$Response.data
    if ($data.relations.self.type -cne 'tasks' -or [string]$data.relations.self.id -cne $TaskId -or $data.relations.parent.type -cne 'sites' -or [guid]$data.relations.parent.id -ne $SiteId) { throw 'Task or site identity mismatch.' }
    if ($data.state -cnotin @('Idle','InProgress','Success','Error')) { throw 'Unknown task state; reconcile without retry.' }
    $progress=$null
    if ($data.PSObject.Properties['progress']) {
        $p=0
        if (-not [int]::TryParse([string]$data.progress,[ref]$p) -or $p -lt 0 -or $p -gt 100) { throw 'Invalid task progress.' }
        $progress=$p
    }
    if ($null -ne $progress -and (($progress -eq 100) -ne ($data.state -in @('Success','Error')))) { throw 'Inconsistent terminal state.' }
    $errorCode=$null
    if ($data.PSObject.Properties['errorCode']) {
        $code=0
        if ([int]::TryParse([string]$data.errorCode,[ref]$code)) { $errorCode=$code }
    }
    [pscustomobject]@{
        taskId=$TaskId; siteId=$SiteId.ToString(); state=[string]$data.state; progress=$progress; errorCode=$errorCode
        status=switch ($data.state) { 'Success' { 'server-success-observation-required' }; 'Error' { 'server-error-reconciliation-required' }; default { 'server-task-pending' } }
        completionVerified=$false; executionAllowed=$false; productionApproved=$false; retirementAllowed=$false
    }
}

function Get-XProtectMoveTaskObservation {
    [CmdletBinding()]
    param([Parameter(Mandatory)][uri]$Gateway,[Parameter(Mandatory)][securestring]$Token,[Parameter(Mandatory)][string]$TaskId,[Parameter(Mandatory)][guid]$SiteId)
    if ($TaskId -cnotmatch '\A[0-9]{1,20}\z' -or $SiteId -eq [guid]::Empty -or $Token.Length -eq 0) { throw 'Invalid task query.' }
    $base=Get-XProtectApiBase -Gateway $Gateway
    $pointer=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($Token)
    $headers=@{}
    try {
        $headers.Authorization='Bearer '+[Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
        try {
            $response=Invoke-RestMethod -Method Get -Uri ($base+'/tasks/'+$TaskId) -Headers $headers -MaximumRedirection 0 -TimeoutSec 30 -ErrorAction Stop
            ConvertFrom-XProtectMoveTask -Response $response -TaskId $TaskId -SiteId $SiteId
        }
        catch { throw 'Task unavailable or response not recognized. Do not resubmit or infer success; reconcile topology and recordings.' }
    }
    finally { $headers.Clear(); [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer) }
}

# Synthetic transport only. A durable, exclusive intent precedes the simulated
# submission. A crash or malformed receipt leaves the intent and blocks replay.
function Invoke-XProtectMoveFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Folder,[Parameter(Mandatory)][guid]$HardwareId,[Parameter(Mandatory)][guid]$SourceRecorder,
        [Parameter(Mandatory)][guid]$TargetRecorder,[Parameter(Mandatory)][ValidateSet('Accepted','TransportLost','MalformedReceipt')][string]$Scenario)
    Import-Module (Join-Path $PSScriptRoot 'Workspace.psm1') -ErrorAction Stop
    Import-Module (Join-Path $PSScriptRoot 'BackupPackage.psm1') -ErrorAction Stop
    $local=Assert-PackageLocalPath -Path $Folder
    if (-not (Test-Path -LiteralPath $local -PathType Container)) { throw 'Existing synthetic workspace required.' }
    $request=New-XProtectMoveRequest -HardwareId $HardwareId -SourceRecorder $SourceRecorder -TargetRecorder $TargetRecorder
    $intentPath=Join-Path $local ('fixture-'+$request.hardwareId+'-intent.json')
    $receiptPath=Join-Path $local ('fixture-'+$request.hardwareId+'-receipt.json')
    Write-MigrationJson -Path $intentPath -Data ([pscustomobject]@{ mode='SyntheticOnly'; request=$request; createdAtUtc=[DateTime]::UtcNow.ToString('o'); executionAllowed=$false })
    if ($Scenario -eq 'TransportLost') { return [pscustomobject]@{ status='synthetic-uncertain-no-retry'; executionAllowed=$false } }
    $response=if ($Scenario -eq 'Accepted') { [pscustomobject]@{ result=[pscustomobject]@{ state='Idle'; path=[pscustomobject]@{ type='tasks'; id='33' } } } } else { [pscustomobject]@{ result=[pscustomobject]@{ state='Idle' } } }
    try { $receipt=ConvertFrom-XProtectMoveReceipt -Response $response }
    catch { return [pscustomobject]@{ status='synthetic-uncertain-no-retry'; executionAllowed=$false } }
    Write-MigrationJson -Path $receiptPath -Data ([pscustomobject]@{ mode='SyntheticOnly'; intentSha256=(Get-FileHash -LiteralPath $intentPath -Algorithm SHA256).Hash; receipt=$receipt; executionAllowed=$false })
    [pscustomobject]@{ status='synthetic-task-accepted'; taskId=$receipt.taskId; receiptPath=$receiptPath; executionAllowed=$false }
}

Export-ModuleMember -Function Get-XProtectApiBase, ConvertTo-XProtectInventoryItem, ConvertFrom-XProtectCollectionResponse, Get-XProtectConfigurationInventory, ConvertFrom-XProtectMoveCapability, Get-XProtectMoveCapability, New-XProtectMoveRequest, ConvertFrom-XProtectMoveReceipt, ConvertFrom-XProtectMoveTask, Get-XProtectMoveTaskObservation, Invoke-XProtectMoveFixture
