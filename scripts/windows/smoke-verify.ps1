# Non-interactive smoke checks after setup (Windows).
$ErrorActionPreference = "Continue"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$VersionFile = Join-Path $Root "VERSION"
$ToolkitVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { "unknown" }
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b" }
$SecretName = if ($env:JIRA_MCP_SECRET_NAME) { $env:JIRA_MCP_SECRET_NAME } else { "jira-mcp-atlassian.api_token" }
$ServerYaml = Join-Path $Root "templates\docker-mcp\jira-mcp-atlassian.yaml"
$Fail = 0

function Pass([string]$Msg) { Write-Host "PASS  $Msg" }
function Fail([string]$Msg) { Write-Host "FAIL  $Msg"; $script:Fail = 1 }
function Info([string]$Msg) { Write-Host "INFO  $Msg" }

Write-Host "=== jira-mcp-toolkit smoke verify (v$ToolkitVersion) ==="
Write-Host ""

function Get-Python {
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    return $py
}

function Test-NoToken([string]$Path) {
    if (-not (Test-Path $Path)) {
        Info "skip missing: $Path"
        return
    }
    $py = Get-Python
    if (-not $py) {
        Info "Python missing — skip JSON token scan for $Path"
        return
    }
    $code = @'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
servers = data.get("mcpServers") or data.get("servers") or {}
for name, entry in servers.items():
    if name not in ("jira", "jira-readonly"):
        continue
    env = (entry or {}).get("env") or {}
    for k, v in env.items():
        if k.upper() in ("JIRA_API_TOKEN", "ATLASSIAN_API_TOKEN") and str(v).strip():
            print(f"{name}.env.{k} is set in config")
            sys.exit(1)
sys.exit(0)
'@
    # Code goes on stdin: Windows PowerShell 5.1 strips embedded double quotes
    # from native-command arguments, which corrupts `python -c $code`.
    $code | & $py.Source - $Path
    if ($LASTEXITCODE -eq 0) { Pass "no plaintext Jira token in $Path" }
    else { Fail "plaintext token risk in $Path" }
}

Test-NoToken (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-NoToken (Join-Path $env:USERPROFILE ".claude.json")
Test-NoToken (Join-Path $env:APPDATA "Code\User\mcp.json")

function Test-GatewayLaunch([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    $py = Get-Python
    if (-not $py) {
        Info "Python missing — skip gateway launch check for $Path"
        return
    }
    $code = @'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
servers = data.get("mcpServers") or data.get("servers") or {}
bad = []
checked = 0
expected = {
    "jira-readonly": ["mcp", "gateway", "run", "--profile", "jira_readonly"],
    "jira": ["mcp", "gateway", "run", "--profile", "jira"],
}
for name, want_args in expected.items():
    entry = servers.get(name)
    if not isinstance(entry, dict):
        continue
    checked += 1
    cmd = str(entry.get("command") or "")
    args = entry.get("args") or []
    if cmd != "docker" or list(args) != want_args:
        bad.append(f"{name}: command={cmd!r} args={args!r}")
    if entry.get("env"):
        bad.append(f"{name}: unexpected env block")
if checked and bad:
    print("; ".join(bad))
    sys.exit(1)
sys.exit(0)
'@
    $code | & $py.Source - $Path
    if ($LASTEXITCODE -eq 0) {
        Pass "agent entries use docker mcp gateway run in $Path (or no jira entries)"
    } else {
        Fail "jira agent entries must be docker mcp gateway run --profile … in $Path"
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
    Write-Host "In your agent(s), confirm only the enabled Jira tools appear for jira-readonly / jira."
    exit 0
}
Write-Host "Smoke verify reported failures."
exit 1
