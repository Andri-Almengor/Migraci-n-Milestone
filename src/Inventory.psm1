# Responsibility: collect allowlisted local Windows and XProtect metadata, without
# changing the host. Each failed probe is explicit; unknown is never treated as absent.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Invoke-InventoryProbe {
    param([string]$Name, [scriptblock]$Action)

    try {
        [pscustomobject]@{
            name = $Name
            status = 'ok'
            data = @(& $Action)
            error = $null
        }
    }
    catch {
        # Avoid raw exception messages that might include connection details.
        [pscustomobject]@{
            name = $Name
            status = 'error'
            data = @()
            error = $_.Exception.GetType().FullName
        }
    }
}

function Get-InstalledXProtectProducts {
    $roots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($root in $roots) {
        if (Test-Path -Path $root) {
            Get-ItemProperty -Path $root | Where-Object {
                $_.PSObject.Properties['DisplayName'] -and
                $_.DisplayName -match 'Milestone|XProtect'
            } | Select-Object DisplayName, DisplayVersion, Publisher, InstallLocation
        }
    }
}

function Get-LocalSqlInstances {
    $key = 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL'
    if (Test-Path -LiteralPath $key) {
        $item = Get-ItemProperty -LiteralPath $key
        $item.PSObject.Properties | Where-Object {
            $_.Name -notin @('PSPath', 'PSParentPath', 'PSChildName', 'PSDrive', 'PSProvider')
        } | ForEach-Object {
            [pscustomobject]@{ name = $_.Name; instanceId = [string]$_.Value }
        }
    }
}

function Get-MigrationInventory {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Origin','Destination')][string]$Role)

    if ($env:OS -ne 'Windows_NT') {
        throw 'Inventory requires Windows.'
    }
    if (-not [Environment]::Is64BitProcess) { throw 'Use 64-bit PowerShell for registry inventory.' }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    $elevated = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

    $probes = @(
        Invoke-InventoryProbe 'operatingSystem' {
            Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, OSArchitecture
        }
        Invoke-InventoryProbe 'computer' {
            Get-CimInstance Win32_ComputerSystem | Select-Object Name, Domain, PartOfDomain, TotalPhysicalMemory
        }
        Invoke-InventoryProbe 'products' { Get-InstalledXProtectProducts }
        Invoke-InventoryProbe 'services' {
            Get-CimInstance Win32_Service | Where-Object {
                $_.Name -match 'Milestone|XProtect|VideoOS|MSSQL|SQLAgent|SQLBrowser|^W3SVC$|^WAS$' -or
                $_.DisplayName -match 'Milestone|XProtect|VideoOS|SQL Server'
            } | Select-Object Name, DisplayName, State, StartMode, StartName
        }
        Invoke-InventoryProbe 'sqlInstances' { Get-LocalSqlInstances }
        Invoke-InventoryProbe 'network' {
            Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled = TRUE' |
                Select-Object Description, IPAddress, IPSubnet, DefaultIPGateway, DNSServerSearchOrder, DHCPEnabled
        }
        Invoke-InventoryProbe 'volumes' {
            Get-CimInstance Win32_LogicalDisk -Filter 'DriveType = 3' |
                Select-Object DeviceID, FileSystem, Size, FreeSpace
        }
        Invoke-InventoryProbe 'certificates' {
            Get-ChildItem Cert:\LocalMachine\My |
                Select-Object Subject, Thumbprint, NotAfter, HasPrivateKey
        }
        Invoke-InventoryProbe 'iis' {
            if (-not (Get-Module -ListAvailable -Name WebAdministration)) {
                throw 'IIS administration module unavailable.'
            }
            Import-Module WebAdministration -ErrorAction Stop
            Get-Website | Select-Object Name, ID, State, PhysicalPath
        }
    )
    $productProbe = $probes | Where-Object name -eq 'products'
    $serviceProbe = $probes | Where-Object name -eq 'services'
    $names = @($productProbe.data | Where-Object { $null -ne $_ } | ForEach-Object { $_.DisplayName }) +
        @($serviceProbe.data | Where-Object { $null -ne $_ } | ForEach-Object { $_.DisplayName })
    $roles = @()
    if ($names -match 'Management Server') { $roles += 'ManagementServer' }
    if ($names -match 'Recording Server') { $roles += 'RecordingServer' }

    [pscustomobject]@{
        schemaVersion = 1
        collectedAtUtc = [DateTime]::UtcNow.ToString('o')
        computerName = $env:COMPUTERNAME
        operatorRole = $Role
        elevated = $elevated
        detectedRoles = $roles
        roleDetection = 'heuristic-unverified'
        status = if (@($probes | Where-Object status -ne 'ok').Count -gt 0 -or -not $elevated) { 'partial' } else { 'collected' }
        probes = $probes
        notCollected = @(
            'Actual SQL connection and databases', 'XProtect edition/build/patch verification',
            'Remote recording servers and hardware', 'Storage and retention configuration',
            'Encryption and system configuration password', 'License status',
            'IIS bindings and certificate mapping', 'Plugin configuration', 'Device packs'
        )
    }
}

Export-ModuleMember -Function Get-MigrationInventory
