# Responsibility: compare a vendor-generated argument template with an operator's
# reviewed copy. Only value changes are supported; no undocumented keys are created.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Read-InstallerArgumentDocument {
    param([string]$Path)
    $item = Get-Item -LiteralPath $Path -Force
    if ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        $item.Length -le 0 -or $item.Length -gt 10MB) { throw 'Invalid argument XML file.' }
    $settings = New-Object System.Xml.XmlReaderSettings
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 10000000
    $reader = [System.Xml.XmlReader]::Create($item.FullName,$settings)
    try {
        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.Load($reader)
    }
    finally { $reader.Dispose() }
    if ($document.DocumentElement.LocalName -ne 'CommandLineArguments') { throw 'Unsupported installer argument root.' }
    return ,$document
}

function Get-InstallerArgumentEntries {
    param([System.Xml.XmlDocument]$Document)
    $entries = @{}
    $nodes = @($Document.SelectNodes("//*[local-name()='KeyValueParametersOfStringString']"))
    if ($nodes.Count -lt 1 -or $nodes.Count -gt 10000) { throw 'Unsupported argument parameter format.' }
    foreach ($node in $nodes) {
        $keys = @($node.SelectNodes("./*[local-name()='Key']"))
        $values = @($node.SelectNodes("./*[local-name()='Value']"))
        if ($keys.Count -ne 1 -or $values.Count -ne 1 -or
            @($keys[0].SelectNodes('./*')).Count -ne 0 -or @($values[0].SelectNodes('./*')).Count -ne 0) {
            throw 'Unsupported argument key/value structure.'
        }
        $key = $keys[0].InnerText
        if ($key -notmatch '\A[A-Za-z0-9_.-]{1,128}\z' -or $entries.ContainsKey($key)) {
            throw 'Invalid or ambiguous argument key. Use a version-specific adapter.'
        }
        $entries[$key] = $values[0]
    }
    return $entries
}

function Compare-InstallerArgumentFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Template,[Parameter(Mandatory)][string]$Reviewed)
    $original = Read-InstallerArgumentDocument $Template
    $edited = Read-InstallerArgumentDocument $Reviewed
    $before = Get-InstallerArgumentEntries $original
    $after = Get-InstallerArgumentEntries $edited
    if ($before.Count -ne $after.Count) { throw 'Parameter set differs from generated template.' }
    $changed = @()
    foreach ($key in @($before.Keys | Sort-Object)) {
        if (-not $after.ContainsKey($key)) { throw 'Generated parameter removed or renamed.' }
        $value = $after[$key].InnerText
        # Some vendor fields store plaintext even when named ENCRYPTEDPASSWORD.
        # This preview supports no nonempty secret fields or embedded SQL credentials.
        if (($key -match '(?i)password|passwd|pwd|secret|token|private.?key|credential' -and
             -not [string]::IsNullOrWhiteSpace($value)) -or
            $value -match '(?i)(?:password|pwd|access.?token|client.?secret)\s*=|://[^/\s]*@') {
            throw 'Credential-bearing arguments are not supported by the laboratory preview.'
        }
        if ($before[$key].InnerText -cne $value) { $changed += $key }
        # Normalize only the recognized values; compare all remaining structure.
        $before[$key].InnerText = 'DMS_VALUE'
        $after[$key].InnerText = 'DMS_VALUE'
    }
    if ($original.DocumentElement.OuterXml -cne $edited.DocumentElement.OuterXml) {
        throw 'XML structure differs beyond recognized parameter values.'
    }
    [pscustomobject]@{
        status = 'structure-matches-review-required'; parameterCount = $before.Count
        changedKeys = $changed; valuesExported = $false; executionAllowed = $false
    }
}

function New-LabInstallationArguments {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$ArgumentsPath,[Parameter(Mandatory)][string]$LicensePath)
    foreach ($path in @($ArgumentsPath,$LicensePath)) {
        if ($path -notmatch '^[A-Za-z]:\\' -or $path -match '["\r\n]' -or $path.EndsWith('\')) {
            throw 'Expected absolute local file path.'
        }
    }
    if ([IO.Path]::GetExtension($ArgumentsPath) -ne '.xml' -or [IO.Path]::GetExtension($LicensePath) -ne '.lic') {
        throw 'Expected XML arguments and LIC license.'
    }
    return ('--quiet --arguments="' + $ArgumentsPath + '" --license="' + $LicensePath + '"')
}

Export-ModuleMember -Function Compare-InstallerArgumentFiles, New-LabInstallationArguments
