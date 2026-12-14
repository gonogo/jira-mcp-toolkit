# Key-scoped merge of MCP server entries into a client config file with backup.
# Windows PowerShell counterpart of scripts/merge-mcp.py — keep in sync.
#
# Usage:
#   .\Merge-Mcp.ps1 -Config PATH -ServersKey mcpServers|servers -Entries PATH.json [-VscodeStdio]
#
# Entries JSON is an object of server-name -> server definition (no wrapper key).
# Only those keys are added/replaced; other servers are left alone.

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Config,
    [Parameter(Mandatory = $true)][ValidateSet("mcpServers", "servers")][string]$ServersKey,
    [Parameter(Mandatory = $true)][string]$Entries,
    [switch]$VscodeStdio
)

$ErrorActionPreference = "Stop"

function ConvertTo-Hashtable {
    param([Parameter(Mandatory = $false)]$InputObject)
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [hashtable]) { return $InputObject }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $InputObject.Keys) {
            $h["$k"] = ConvertTo-Hashtable -InputObject $InputObject[$k]
        }
        return $h
    }
    if ($InputObject -is [pscustomobject]) {
        $h = @{}
        foreach ($p in $InputObject.PSObject.Properties) {
            $h[$p.Name] = ConvertTo-Hashtable -InputObject $p.Value
        }
        return $h
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in $InputObject) {
            $list.Add((ConvertTo-Hashtable -InputObject $item)) | Out-Null
        }
        return , $list.ToArray()
    }
    return $InputObject
}

function Read-JsonObject {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @{} }
    $text = [System.IO.File]::ReadAllText($Path).Trim()
    if (-not $text) { return @{} }
    $data = $text | ConvertFrom-Json
    $hash = ConvertTo-Hashtable -InputObject $data
    if ($hash -isnot [hashtable]) {
        throw "${Path}: expected a JSON object at the top level"
    }
    return $hash
}

function Write-JsonUtf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)]$Object
    )
    $json = ConvertTo-Json -InputObject $Object -Depth 20
    if (-not $json.EndsWith("`n")) { $json = $json + "`n" }
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    [System.IO.File]::WriteAllText($Path, $json, $utf8NoBom)
}

function Backup-Config {
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $stamp = [DateTime]::UtcNow.ToString("yyyyMMddTHHmmssZ")
    $dir = Split-Path -Parent $Path
    $name = Split-Path -Leaf $Path
    $bak = Join-Path $dir ("{0}.bak.{1}" -f $name, $stamp)
    Copy-Item -LiteralPath $Path -Destination $bak
    return $bak
}

$entriesObj = Read-JsonObject -Path $Entries
if ($entriesObj.Count -eq 0) {
    throw "No server entries in $Entries"
}

if ($VscodeStdio) {
    foreach ($name in @($entriesObj.Keys)) {
        $entry = $entriesObj[$name]
        if ($entry -isnot [hashtable]) {
            throw ("entry '{0}' must be an object" -f $name)
        }
        if (-not $entry.ContainsKey("type")) {
            $entry["type"] = "stdio"
        }
    }
}

$configObj = Read-JsonObject -Path $Config
$servers = $null
if ($configObj.ContainsKey($ServersKey)) {
    $servers = $configObj[$ServersKey]
}
if ($null -eq $servers) {
    $servers = @{}
} elseif ($servers -isnot [hashtable]) {
    throw ("{0}: '{1}' must be an object" -f $Config, $ServersKey)
}

$bak = Backup-Config -Path $Config
if ($bak) { Write-Host "Backup: $bak" }

foreach ($name in @($entriesObj.Keys)) {
    $servers[$name] = $entriesObj[$name]
    Write-Host "Merged server key: $name"
}

$configObj[$ServersKey] = $servers
Write-JsonUtf8NoBom -Path $Config -Object $configObj
Write-Host "Wrote: $Config"
