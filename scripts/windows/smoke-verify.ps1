# Non-interactive smoke checks after setup (Windows).
$ErrorActionPreference = "Continue"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$VersionFile = Join-Path $Root "VERSION"
$ToolkitVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { "unknown" }
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/gonogo/mcp-atlassian:embed-attachment@sha256:19846ec8ef2411571392df4740eb656550f39804378b6695bb050f63ab85f412" }
$SecretName = if ($env:JIRA_MCP_SECRET_NAME) { $env:JIRA_MCP_SECRET_NAME } else { "jira-mcp-atlassian.api_token" }
$ServerYaml = Join-Path $Root "templates\docker-mcp\jira-mcp-atlassian.yaml"
$Fail = 0

function Pass([string]$Msg) { Write-Host "PASS  $Msg" }
function Fail([string]$Msg) { Write-Host "FAIL  $Msg"; $script:Fail = 1 }
function Info([string]$Msg) { Write-Host "INFO  $Msg" }

Write-Host "=== jira-mcp-toolkit smoke verify (v$ToolkitVersion) ==="
Write-Host ""

function ConvertTo-HashtableLocal($InputObject) {
    if ($null -eq $InputObject) { return $null }
    if ($InputObject -is [hashtable]) { return $InputObject }
    if ($InputObject -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $InputObject.Keys) {
            $h["$k"] = ConvertTo-HashtableLocal $InputObject[$k]
        }
        return $h
    }
    if ($InputObject -is [pscustomobject]) {
        $h = @{}
        foreach ($p in $InputObject.PSObject.Properties) {
            $h[$p.Name] = ConvertTo-HashtableLocal $p.Value
        }
        return $h
    }
    if ($InputObject -is [System.Collections.IEnumerable] -and $InputObject -isnot [string]) {
        $list = New-Object System.Collections.Generic.List[object]
        foreach ($item in $InputObject) {
            $list.Add((ConvertTo-HashtableLocal $item)) | Out-Null
        }
        return , $list.ToArray()
    }
    return $InputObject
}

function Read-AgentConfig([string]$Path) {
    try {
        $text = [System.IO.File]::ReadAllText($Path).Trim()
        if (-not $text) { return @{} }
        $obj = ConvertTo-HashtableLocal ($text | ConvertFrom-Json)
        if ($obj -isnot [hashtable]) { return @{} }
        return $obj
    } catch {
        return @{}
    }
}

function Get-ServersMap($ConfigObj) {
    if ($ConfigObj.ContainsKey("mcpServers") -and $ConfigObj["mcpServers"] -is [hashtable]) {
        return $ConfigObj["mcpServers"]
    }
    if ($ConfigObj.ContainsKey("servers") -and $ConfigObj["servers"] -is [hashtable]) {
        return $ConfigObj["servers"]
    }
    return @{}
}

function Test-NoToken([string]$Path) {
    if (-not (Test-Path $Path)) {
        Info "skip missing: $Path"
        return
    }
    $data = Read-AgentConfig -Path $Path
    $servers = Get-ServersMap -ConfigObj $data
    $bad = $false
    foreach ($name in @("jira", "jira-readonly")) {
        if (-not $servers.ContainsKey($name)) { continue }
        $entry = $servers[$name]
        if ($entry -isnot [hashtable]) { continue }
        $envMap = $null
        if ($entry.ContainsKey("env")) { $envMap = $entry["env"] }
        if ($envMap -isnot [hashtable]) { continue }
        foreach ($k in @($envMap.Keys)) {
            $upper = "$k".ToUpperInvariant()
            if ($upper -in @("JIRA_API_TOKEN", "ATLASSIAN_API_TOKEN")) {
                $v = "$($envMap[$k])".Trim()
                if ($v) {
                    Write-Host ("{0}.env.{1} is set in config" -f $name, $k)
                    $bad = $true
                }
            }
        }
    }
    if (-not $bad) { Pass "no plaintext Jira token in $Path" }
    else { Fail "plaintext token risk in $Path" }
}

Test-NoToken (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-NoToken (Join-Path $env:USERPROFILE ".claude.json")
Test-NoToken (Join-Path $env:APPDATA "Code\User\mcp.json")

function Test-GatewayLaunch([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    $data = Read-AgentConfig -Path $Path
    $servers = Get-ServersMap -ConfigObj $data
    $expected = @{
        "jira-readonly" = @("mcp", "gateway", "run", "--profile", "jira_readonly")
        "jira"          = @("mcp", "gateway", "run", "--profile", "jira")
    }
    $bad = New-Object System.Collections.Generic.List[string]
    $checked = 0
    foreach ($name in @($expected.Keys)) {
        if (-not $servers.ContainsKey($name)) { continue }
        $entry = $servers[$name]
        if ($entry -isnot [hashtable]) { continue }
        $checked++
        $cmd = ""
        if ($entry.ContainsKey("command")) { $cmd = "$($entry['command'])" }
        $argsList = @()
        if ($entry.ContainsKey("args") -and $null -ne $entry["args"]) {
            $argsList = @($entry["args"] | ForEach-Object { "$_" })
        }
        $want = $expected[$name]
        $argsMatch = ($argsList.Count -eq $want.Count)
        if ($argsMatch) {
            for ($i = 0; $i -lt $want.Count; $i++) {
                if ($argsList[$i] -ne $want[$i]) { $argsMatch = $false; break }
            }
        }
        if ($cmd -ne "docker" -or -not $argsMatch) {
            $bad.Add(("{0}: command={1} args=[{2}]" -f $name, $cmd, ($argsList -join ", "))) | Out-Null
        }
        if ($entry.ContainsKey("env") -and $null -ne $entry["env"]) {
            $envVal = $entry["env"]
            $hasEnv = $false
            if ($envVal -is [hashtable] -and $envVal.Count -gt 0) { $hasEnv = $true }
            elseif ($envVal -is [pscustomobject] -and @($envVal.PSObject.Properties).Count -gt 0) { $hasEnv = $true }
            if ($hasEnv) {
                $bad.Add(("{0}: unexpected env block" -f $name)) | Out-Null
            }
        }
    }
    if ($checked -gt 0 -and $bad.Count -gt 0) {
        Write-Host ($bad -join "; ")
        Fail "jira agent entries must be docker mcp gateway run --profile … in $Path"
    } else {
        Pass "agent entries use docker mcp gateway run in $Path (or no jira entries)"
    }
}

Test-GatewayLaunch (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-GatewayLaunch (Join-Path $env:USERPROFILE ".claude.json")
Test-GatewayLaunch (Join-Path $env:APPDATA "Code\User\mcp.json")

if (Get-Command docker -ErrorAction SilentlyContinue) {
    docker info 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        docker mcp version 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            $ver = (& docker mcp version 2>$null | Out-String).Trim()
            Pass "docker mcp available ($ver)"
        } else {
            Fail "docker mcp unavailable — enable MCP Toolkit in Docker Desktop"
        }
        docker image inspect $Image 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) { Pass "Docker image present: $Image" }
        else { Fail "Docker image missing: $Image" }

        $secrets = (& docker mcp secret ls 2>$null | Out-String)
        if ($secrets -like "*$SecretName*") { Pass "Docker MCP secret $SecretName exists" }
        else { Info "Docker MCP secret $SecretName not found (run setup if expected)" }

        $profiles = (& docker mcp profile list 2>$null | Out-String)
        if ($profiles -match '(?m)^jira_readonly\b' -or $profiles -match '(?m)^jira\b') {
            Pass "Docker MCP profile jira_readonly and/or jira exists"
        } else {
            Info "Docker MCP profiles jira_readonly/jira not found (run setup if expected)"
        }
    } else {
        Info "Docker not running — skip Toolkit/image checks"
    }
} else {
    Info "Docker not on PATH — skip Toolkit/image checks"
}

if (Test-Path $ServerYaml) {
    $yaml = Get-Content -Raw $ServerYaml
    if ($yaml -like "*$Image*") { Pass "server YAML pins expected image digest" }
    else { Fail "server YAML missing expected image pin" }
} else {
    Fail "missing $ServerYaml"
}

if (Get-Command kontext -ErrorAction SilentlyContinue) {
    & kontext doctor
    if ($LASTEXITCODE -eq 0) { Pass "kontext doctor" }
    else { Fail "kontext doctor reported problems" }
} else {
    Info "kontext not on PATH — recommended but optional"
}

Write-Host ""
if ($Fail -eq 0) {
    Write-Host "Smoke verify finished with no failures."
    Write-Host "In your agent(s), confirm jira-readonly shows search, get issue, Development panel, fields, and versions (no writes)."
    exit 0
}
Write-Host "Smoke verify reported failures."
exit 1
