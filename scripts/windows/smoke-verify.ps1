# Non-interactive smoke checks after setup (Windows).
$ErrorActionPreference = "Continue"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b" }
$Fail = 0

function Pass([string]$Msg) { Write-Host "PASS  $Msg" }
function Fail([string]$Msg) { Write-Host "FAIL  $Msg"; $script:Fail = 1 }
function Info([string]$Msg) { Write-Host "INFO  $Msg" }

Write-Host "=== hardened-jira-mcp smoke verify ==="
Write-Host ""

function Test-NoToken([string]$Path) {
    if (-not (Test-Path $Path)) {
        Info "skip missing: $Path"
        return
    }
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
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
    & $py.Source -c $code $Path
    if ($LASTEXITCODE -eq 0) { Pass "no plaintext Jira token in $Path" }
    else { Fail "plaintext token risk in $Path" }
}

Test-NoToken (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-NoToken (Join-Path $env:USERPROFILE ".claude.json")
Test-NoToken (Join-Path $env:APPDATA "Code\User\mcp.json")

function Test-GatewayUrl([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) {
        Info "Python missing — skip JIRA_URL gateway check for $Path"
        return
    }
    $code = @'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
servers = data.get("mcpServers") or data.get("servers") or {}
bad = []
checked = 0
for name, entry in servers.items():
    if name not in ("jira", "jira-readonly"):
        continue
    checked += 1
    url = str(((entry or {}).get("env") or {}).get("JIRA_URL") or "")
    if not url.startswith("https://api.atlassian.com/ex/jira/"):
        bad.append(f"{name}: {url or '(missing)'}")
if checked and bad:
    print("; ".join(bad))
    sys.exit(1)
sys.exit(0)
'@
    & $py.Source -c $code $Path
    if ($LASTEXITCODE -eq 0) {
        Pass "JIRA_URL uses scoped-token gateway in $Path (or no jira entries)"
    } else {
        Fail "JIRA_URL must be https://api.atlassian.com/ex/jira/<cloudId> in $Path (scoped tokens fail on *.atlassian.net)"
    }
}

Test-GatewayUrl (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-GatewayUrl (Join-Path $env:USERPROFILE ".claude.json")
Test-GatewayUrl (Join-Path $env:APPDATA "Code\User\mcp.json")

function Test-MatchingJiraUrls([string]$Path) {
    if (-not (Test-Path $Path)) { return }
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) {
        Info "Python missing — skip matching JIRA_URL check for $Path"
        return
    }
    $code = @'
import json, sys
path = sys.argv[1]
data = json.load(open(path, encoding="utf-8"))
servers = data.get("mcpServers") or data.get("servers") or {}
urls = {}
for name in ("jira", "jira-readonly"):
    entry = servers.get(name)
    if not isinstance(entry, dict):
        continue
    urls[name] = str((entry.get("env") or {}).get("JIRA_URL") or "")
if len(urls) >= 2 and list(urls.values())[0] != list(urls.values())[1]:
    print(f"jira={urls.get('jira')!r} jira-readonly={urls.get('jira-readonly')!r}")
    sys.exit(1)
sys.exit(0)
'@
    & $py.Source -c $code $Path
    if ($LASTEXITCODE -eq 0) {
        Pass "jira / jira-readonly JIRA_URL match in $Path (or only one present)"
    } else {
        Fail "jira and jira-readonly JIRA_URL differ in $Path (re-run setup to sync sibling env)"
    }
}

Test-MatchingJiraUrls (Join-Path $env:USERPROFILE ".cursor\mcp.json")
Test-MatchingJiraUrls (Join-Path $env:USERPROFILE ".claude.json")
Test-MatchingJiraUrls (Join-Path $env:APPDATA "Code\User\mcp.json")

if (Get-Command docker -ErrorAction SilentlyContinue) {
    docker image inspect $Image 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { Pass "Docker image present: $Image" }
    else { Fail "Docker image missing: $Image" }
} else {
    Info "Docker not on PATH — skip image check"
}

try {
    Import-Module CredentialManager -ErrorAction Stop
    $cred = Get-StoredCredential -Target "jira-mcp-token" -ErrorAction SilentlyContinue
    if ($cred) { Pass "Credential Manager target jira-mcp-token exists" }
    else { Info "Credential Manager target jira-mcp-token not found (run setup if expected)" }
} catch {
    Info "CredentialManager module not available — skip credential check"
}

$launcher = Join-Path $Root "scripts\windows\run-jira-mcp.ps1"
if (Test-Path $launcher) { Pass "run-jira-mcp.ps1 present" }
else { Fail "run-jira-mcp.ps1 missing" }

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
