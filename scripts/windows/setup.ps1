# Interactive setup for hardened-jira-mcp on Windows.
$ErrorActionPreference = "Stop"

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b" }
$DefaultSiteUrl = "https://eaflood.atlassian.net"
$DefaultFilter = "SUB"
$ReadonlyTools = "jira_search,jira_get_issue"
$WriteTools = "jira_search,jira_get_issue,jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue"
# Classic scopes for Create API token with scopes (id.atlassian.com).
# /myself (setup verify + MCP startup) needs read:jira-user; search/get need read:jira-work.
$ReadonlyScopes = "read:jira-work, read:jira-user"
$WriteScopes = "read:jira-work, write:jira-work, read:jira-user"
$TotalSteps = 7

# --- TUI helpers (zero deps) ---
$UseColor = $true
if ($env:NO_COLOR) { $UseColor = $false }
if (-not [Environment]::UserInteractive) { $UseColor = $false }

function Write-Color([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Gray, [switch]$NoNewline) {
    if ($UseColor) {
        if ($NoNewline) {
            Write-Host $Text -ForegroundColor $Color -NoNewline
        } else {
            Write-Host $Text -ForegroundColor $Color
        }
    } else {
        if ($NoNewline) {
            Write-Host $Text -NoNewline
        } else {
            Write-Host $Text
        }
    }
}

function Show-Banner {
    Write-Host ""
    Write-Color "┌──────────────────────────────────────────────┐" Cyan
    Write-Color "│  hardened-jira-mcp setup  (Windows)          │" Cyan
    Write-Color "└──────────────────────────────────────────────┘" Cyan
    Write-Color "Repo: $Root" DarkGray
    Write-Host ""
    Write-Color "Press Enter to keep values shown in [brackets]." DarkGray
    Write-Host ""
}

function Show-Step([int]$N, [string]$Title) {
    Write-Host ""
    Write-Color "[$N/$TotalSteps] $Title" Blue
    Write-Color ("-" * 44) DarkGray
}

function Write-Ok([string]$Message) {
    Write-Color "✓ " Green -NoNewline
    Write-Host $Message
}

function Write-Info([string]$Message) {
    Write-Color "→ " Cyan -NoNewline
    Write-Host $Message
}

function Write-Warn([string]$Message) {
    Write-Color "! " Yellow -NoNewline
    Write-Host $Message
}

function Write-Err([string]$Message) {
    Write-Color "✗ " Red -NoNewline
    Write-Host $Message
}

function Read-Ask([string]$Prompt, [string]$Default = "") {
    $hint = if ($Default) { " [$Default]" } else { "" }
    $reply = Read-Host "${Prompt}${hint}"
    if ([string]::IsNullOrWhiteSpace($reply) -and $Default) {
        return $Default
    }
    return $reply
}

function Read-Confirm([string]$Prompt, [string]$Default = "N") {
    $hint = if ($Default -match '^[Yy]$') { "[Y/n]" } else { "[y/N]" }
    $reply = Read-Host "$Prompt $hint"
    if ([string]::IsNullOrWhiteSpace($reply)) { $reply = $Default }
    return ($reply -match '^[Yy]$')
}

function Read-MenuOne([string]$Prompt, [int]$Default, [string[]]$Labels) {
    while ($true) {
        Write-Host $Prompt
        for ($i = 0; $i -lt $Labels.Count; $i++) {
            Write-Host ("  {0}) {1}" -f ($i + 1), $Labels[$i])
        }
        $choice = Read-Ask "Choice" "$Default"
        $n = 0
        if ([int]::TryParse($choice, [ref]$n) -and $n -ge 1 -and $n -le $Labels.Count) {
            return $n
        }
        Write-Warn "Pick a number between 1 and $($Labels.Count)."
    }
}

function Read-MenuMulti([string]$Prompt, [int[]]$Defaults, [string[]]$Labels) {
    $selected = @($false) * $Labels.Count
    foreach ($d in $Defaults) {
        if ($d -ge 1 -and $d -le $Labels.Count) {
            $selected[$d - 1] = $true
        }
    }

    Write-Host $Prompt
    Write-Color "Toggle with numbers (e.g. 2 or 1,3). Enter when done." DarkGray

    while ($true) {
        for ($i = 0; $i -lt $Labels.Count; $i++) {
            if ($selected[$i]) {
                Write-Color "  [x] " Green -NoNewline
                Write-Host ("{0}) {1}" -f ($i + 1), $Labels[$i])
            } else {
                Write-Host ("  [ ] {0}) {1}" -f ($i + 1), $Labels[$i])
            }
        }
        $raw = Read-Host "Toggle / Enter to confirm"
        if ([string]::IsNullOrWhiteSpace($raw)) {
            $picked = @()
            for ($i = 0; $i -lt $Labels.Count; $i++) {
                if ($selected[$i]) { $picked += ($i + 1) }
            }
            if ($picked.Count -eq 0) {
                Write-Warn "Select at least one option."
                continue
            }
            return ,$picked
        }

        $any = $false
        foreach ($tok in ($raw -replace '\s', '' -split ',')) {
            $n = 0
            if ([int]::TryParse($tok, [ref]$n) -and $n -ge 1 -and $n -le $Labels.Count) {
                $selected[$n - 1] = -not $selected[$n - 1]
                $any = $true
            } else {
                Write-Warn "Ignoring invalid choice: $tok"
            }
        }
        if (-not $any) {
            Write-Warn "Enter numbers 1–$($Labels.Count) to toggle, or press Enter to confirm."
        }
        Write-Host ""
    }
}

function Resolve-CloudId([string]$SiteUrl) {
    $tenantUrl = "{0}/_edge/tenant_info" -f $SiteUrl.TrimEnd('/')
    Write-Info "Looking up Cloud ID from $tenantUrl…"
    try {
        $info = Invoke-RestMethod -Uri $tenantUrl -Method Get -TimeoutSec 20
    } catch {
        Write-Err "Could not reach $tenantUrl."
        Write-Err "Check the site URL, or paste the Cloud ID from that page in a browser."
        return $null
    }
    $cloudId = $null
    if ($info.cloudId) { $cloudId = [string]$info.cloudId }
    elseif ($info.cloud_id) { $cloudId = [string]$info.cloud_id }
    if ([string]::IsNullOrWhiteSpace($cloudId)) {
        Write-Err "Could not parse cloudId from tenant_info response."
        return $null
    }
    return $cloudId
}

function Show-ScopedTokenReminder {
    Write-Host ""
    Write-Warn "Scoped token auth failed against the gateway."
    Write-Host "Confirm all of:"
    Write-Host "  • Token from Create API token with scopes (not an unscoped token)"
    Write-Host "  • App Jira; classic scopes for this profile:"
    if ($installWrite) {
        Write-Host "      $WriteScopes"
    } else {
        Write-Host "      $ReadonlyScopes"
    }
    Write-Host "  • Email matches the Atlassian account that owns the token"
    Write-Host "  • API URL is the gateway (setup set: $JiraUrl)"
    Write-Host ("Details: {0}" -f (Join-Path $Root "docs\guide.md#scoped-api-tokens"))
    Write-Host ""
}

# Returns $true on success. Sets script:VerifyHttp to status code (or 0 on transport failure).
function Test-JiraAuth {
    $script:VerifyHttp = 0
    $cred = Get-StoredCredential -Target "jira-mcp-token" -ErrorAction SilentlyContinue
    if (-not $cred) {
        Write-Err "No Credential Manager target jira-mcp-token."
        return $false
    }
    $token = ($cred.GetNetworkCredential().Password).Trim()
    if ([string]::IsNullOrWhiteSpace($token)) {
        Write-Err "Credential Manager target jira-mcp-token is empty."
        return $false
    }

    Write-Info "Checking credentials against $JiraUrl/rest/api/3/myself…"
    Write-Info ("Using stored token (len {0}) with email {1}" -f $token.Length, $JiraUsername)
    $pair = "{0}:{1}" -f $JiraUsername, $token
    $basic = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pair))
    $headers = @{
        Authorization = "Basic $basic"
        Accept        = "application/json"
    }
    try {
        $resp = Invoke-WebRequest -Uri "$JiraUrl/rest/api/3/myself" -Headers $headers -Method Get -TimeoutSec 20 -UseBasicParsing
        $script:VerifyHttp = [int]$resp.StatusCode
        $display = "authenticated"
        try {
            $obj = $resp.Content | ConvertFrom-Json
            if ($obj.displayName) { $display = [string]$obj.displayName }
            elseif ($obj.emailAddress) { $display = [string]$obj.emailAddress }
            elseif ($obj.accountId) { $display = [string]$obj.accountId }
        } catch {}
        Write-Ok "Authenticated as $display"
        return $true
    } catch {
        $ex = $_.Exception
        $detail = $null
        if ($ex.Response) {
            try {
                $script:VerifyHttp = [int]$ex.Response.StatusCode
            } catch {}
            try {
                $reader = New-Object System.IO.StreamReader($ex.Response.GetResponseStream())
                $raw = $reader.ReadToEnd()
                $reader.Close()
                $obj = $raw | ConvertFrom-Json
                if ($obj.message) { $detail = [string]$obj.message }
            } catch {}
        }
        if ($script:VerifyHttp -eq 401 -or $script:VerifyHttp -eq 403) {
            Write-Err ("Jira returned HTTP {0} (authentication/authorization failed)." -f $script:VerifyHttp)
            if ($detail) {
                Write-Err "Jira said: $detail"
                if ($detail -like "*scope does not match*") {
                    Write-Err "Token authenticated but is missing a required scope — include $ReadonlyScopes."
                }
            }
        } elseif ($script:VerifyHttp -gt 0) {
            Write-Err ("Jira returned HTTP {0}." -f $script:VerifyHttp)
            if ($detail) { Write-Err "Jira said: $detail" }
        } else {
            $script:VerifyHttp = 0
            Write-Err "Could not reach $JiraUrl (network or TLS error)."
        }
        return $false
    }
}

function Show-Summary(
    [string]$ApiUrl,
    [string]$SiteUrl,
    [string]$Email,
    [string]$Filter,
    [string]$Profiles,
    [string]$Agents,
    [string]$Kontext
) {
    Write-Host ""
    Write-Color "┌──────────────────────────────────────────────┐" Green
    Write-Color "│  Setup complete                              │" Green
    Write-Color "└──────────────────────────────────────────────┘" Green
    Write-Color "  API URL      " DarkGray -NoNewline; Write-Host $ApiUrl
    Write-Color "  Site URL     " DarkGray -NoNewline; Write-Host $SiteUrl
    Write-Color "  Email        " DarkGray -NoNewline; Write-Host $Email
    Write-Color "  Projects     " DarkGray -NoNewline; Write-Host $Filter
    Write-Color "  Profile(s)   " DarkGray -NoNewline; Write-Host $Profiles
    Write-Color "  Agents       " DarkGray -NoNewline; Write-Host $Agents
    Write-Color "  Kontext      " DarkGray -NoNewline; Write-Host $Kontext
    Write-Host ""
    Write-Info "Restart selected agents so they reload MCP config."
    Write-Info "Verify: no token in mcp.json; agent lists only enabled Jira tools."
    Write-Info ("Guide: {0}" -f (Join-Path $Root "docs\guide.md"))
    Write-Host ""
}

# --- Banner ---
Show-Banner

# --- 1. Docker ---
Show-Step 1 "Docker"
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Err "Docker is required. Install Docker Desktop, then re-run this script."
    throw "Docker is required."
}
try {
    docker info | Out-Null
} catch {
    Write-Err "Docker is installed but not running. Start Docker Desktop, then re-run."
    throw "Docker is not running."
}
Write-Ok "Docker is available"
Write-Info "Pulling pinned image…"
Write-Color $Image DarkGray
docker pull $Image
Write-Ok "Image ready"

# --- 2. Identity ---
Show-Step 2 "Jira identity"
Write-Host "Jira site URL — the address in your browser when using Jira"
Write-Host "(e.g. https://yourcompany.atlassian.net)."
Write-Host "Scoped API tokens need the Atlassian gateway URL, so setup looks up"
Write-Host "your Cloud ID from this site and stores that gateway URL in config."
$JiraSiteUrl = (Read-Ask "Jira site URL" $DefaultSiteUrl).TrimEnd('/')
$CloudId = Resolve-CloudId $JiraSiteUrl
if ([string]::IsNullOrWhiteSpace($CloudId)) {
    Write-Host ""
    Write-Warn "Automatic Cloud ID lookup failed."
    Write-Host "Open $JiraSiteUrl/_edge/tenant_info in a browser and paste the"
    Write-Host "cloudId value (a UUID)."
    while ($true) {
        $CloudId = (Read-Ask "Cloud ID").Trim()
        if (-not [string]::IsNullOrWhiteSpace($CloudId)) { break }
        Write-Warn "Cloud ID is required for scoped tokens."
    }
}
$JiraUrl = "https://api.atlassian.com/ex/jira/$CloudId"
Write-Ok "Cloud ID: $CloudId"
Write-Ok "API URL:  $JiraUrl"
Write-Host ""
Write-Host "Jira email — the Atlassian account that owns the API token."
Write-Host "Required; there is no default."
while ($true) {
    $JiraUsername = Read-Ask "Jira email (API token owner)"
    if (-not [string]::IsNullOrWhiteSpace($JiraUsername)) { break }
    Write-Warn "Email is required."
}
Write-Host ""
Write-Host "Projects filter — comma-separated Jira project keys the assistant may"
Write-Host "access (the ticket prefix, e.g. SUB in SUB-123)."
$JiraProjectsFilter = Read-Ask "Jira projects filter" $DefaultFilter
Write-Ok "Identity set"

# --- 3. Profile ---
Show-Step 3 "Tool profile"
$profileChoice = Read-MenuOne `
    "Which Jira actions may the assistant use? (Enter keeps readonly)" `
    1 `
    @(
        "jira-readonly — search + get issue only (recommended)",
        "jira — adds create / update / comment / transition",
        "both"
    )
$installReadonly = $false
$installWrite = $false
switch ($profileChoice) {
    1 { $installReadonly = $true }
    2 { $installWrite = $true }
    3 { $installReadonly = $true; $installWrite = $true }
}
$profileSummary = @()
if ($installReadonly) { $profileSummary += "jira-readonly" }
if ($installWrite) { $profileSummary += "jira" }
Write-Ok ("Profile: {0}" -f ($profileSummary -join " "))

# --- 4. Token ---
Show-Step 4 "Scoped API token (Credential Manager)"
Write-Host "Create an API token with scopes at:"
Write-Host "  https://id.atlassian.com/manage-profile/security/api-tokens"
Write-Host "Choose Create API token with scopes, app Jira, then:"
if ($installWrite) {
    Write-Host "  Classic scopes: $WriteScopes"
    Write-Host "  (covers search/read plus create, update, comment, transition)"
} else {
    Write-Host "  Classic scopes: $ReadonlyScopes"
    Write-Host "  (read:jira-user is required for auth checks; add write:jira-work later for writes)"
}
Write-Host "Prefer a short expiry. Do not grant delete or admin scopes."
Write-Host ("Details: {0}" -f (Join-Path $Root "docs\guide.md#scoped-api-tokens"))
Write-Host ""
Write-Host "Important: setup verifies the token stored in Credential Manager, not a token"
Write-Host "you only pasted into a one-off curl. If curl worked but the store is stale, replace it."
Write-Host ""
if (-not (Get-Module -ListAvailable -Name CredentialManager)) {
    Write-Info "Installing CredentialManager module for CurrentUser..."
    Install-Module -Name CredentialManager -Scope CurrentUser -Force
}
Import-Module CredentialManager

$existing = Get-StoredCredential -Target "jira-mcp-token" -ErrorAction SilentlyContinue
if ($existing) {
    Write-Info "A Jira API token is already stored in Credential Manager as jira-mcp-token."
    if (Read-Confirm "Replace the existing credential?" "Y") {
        & (Join-Path $Root "scripts\windows\store-token.ps1")
        Write-Ok "Token updated in Credential Manager"
    } else {
        Write-Ok "Keeping existing credential"
    }
} else {
    Write-Info "Next you'll paste your scoped Jira API token. It is stored only in"
    Write-Info "Credential Manager (not in config files). Enter it as the password when prompted."
    & (Join-Path $Root "scripts\windows\store-token.ps1")
    Write-Ok "Token stored in Credential Manager"
}

Write-Host ""
while ($true) {
    if (Test-JiraAuth) { break }
    if ($script:VerifyHttp -eq 401 -or $script:VerifyHttp -eq 403) {
        Show-ScopedTokenReminder
        Write-Warn "A successful one-off curl does not update Credential Manager — paste the working token now."
        if (-not (Read-Confirm "Store a new scoped token in Credential Manager and retry?" "Y")) {
            Write-Err "Setup stopped: Jira credentials were not verified."
            throw "Jira credentials were not verified."
        }
        & (Join-Path $Root "scripts\windows\store-token.ps1")
        Write-Ok "Token updated in Credential Manager"
        continue
    }
    if (-not (Read-Confirm "Retry the credential check?" "Y")) {
        Write-Err "Setup stopped: could not verify Jira credentials."
        throw "Could not verify Jira credentials."
    }
}

# --- 5. Agents ---
Show-Step 5 "Agents"
$agentIndexes = Read-MenuMulti `
    "Which AI apps should get this MCP config? (default: cursor)" `
    @(1) `
    @("cursor", "claude (Claude Code)", "vscode")
$installCursor = $false
$installClaude = $false
$installVscode = $false
$agentSummary = @()
foreach ($idx in $agentIndexes) {
    switch ($idx) {
        1 { $installCursor = $true; $agentSummary += "cursor" }
        2 { $installClaude = $true; $agentSummary += "claude" }
        3 { $installVscode = $true; $agentSummary += "vscode" }
    }
}
Write-Ok ("Agents: {0}" -f ($agentSummary -join " "))

# --- 6. Merge configs ---
Show-Step 6 "Write agent configs"

function New-ServerEntry([string]$Tools) {
    $scriptPath = Join-Path $Root "scripts\windows\run-jira-mcp.ps1"
    return @{
        command = "powershell.exe"
        args    = @(
            "-NoProfile",
            "-NonInteractive",
            "-ExecutionPolicy",
            "Bypass",
            "-File",
            $scriptPath
        )
        env     = @{
            JIRA_URL               = $JiraUrl
            JIRA_USERNAME          = $JiraUsername
            JIRA_PROJECTS_FILTER   = $JiraProjectsFilter
            ENABLED_TOOLS          = $Tools
            MCP_ATLASSIAN_IMAGE    = $Image
        }
    }
}

$entries = @{}
if ($installReadonly) {
    $entries["jira-readonly"] = New-ServerEntry $ReadonlyTools
}
if ($installWrite) {
    $entries["jira"] = New-ServerEntry $WriteTools
}

$tmpEntriesBase = Join-Path $env:TEMP ("hardened-jira-mcp-entries-{0}.json" -f [guid]::NewGuid().ToString("N"))
ConvertTo-Json -InputObject $entries -Depth 8 | Set-Content -Path $tmpEntriesBase -Encoding UTF8

function Sync-SiblingEnv([string]$ConfigPath, [string]$ServersKey, [string]$EntriesPath) {
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) { return $null }
    $code = @'
import json, os, sys
from pathlib import Path
config_path = Path(sys.argv[1])
servers_key = sys.argv[2]
entries_path = Path(sys.argv[3])
pair = ("jira-readonly", "jira")
entries = json.loads(entries_path.read_text(encoding="utf-8"))
if not config_path.exists():
    sys.exit(0)
try:
    config = json.loads(config_path.read_text(encoding="utf-8") or "{}")
except Exception:
    sys.exit(0)
servers = config.get(servers_key) or {}
if not isinstance(servers, dict):
    sys.exit(0)
shared = {
    "JIRA_URL": os.environ["JIRA_URL"],
    "JIRA_USERNAME": os.environ["JIRA_USERNAME"],
    "JIRA_PROJECTS_FILTER": os.environ["JIRA_PROJECTS_FILTER"],
    "MCP_ATLASSIAN_IMAGE": os.environ["MCP_ATLASSIAN_IMAGE"],
}
synced = []
for name in pair:
    if name in entries:
        continue
    sibling = servers.get(name)
    if not isinstance(sibling, dict):
        continue
    env = sibling.get("env")
    if not isinstance(env, dict):
        env = {}
        sibling["env"] = env
    for k, v in shared.items():
        env[k] = v
    entries[name] = sibling
    synced.append(name)
entries_path.write_text(json.dumps(entries, indent=2) + "\n", encoding="utf-8")
if synced:
    print(",".join(synced))
'@
    $env:JIRA_URL = $JiraUrl
    $env:JIRA_USERNAME = $JiraUsername
    $env:JIRA_PROJECTS_FILTER = $JiraProjectsFilter
    $env:MCP_ATLASSIAN_IMAGE = $Image
    $out = & $py.Source -c $code $ConfigPath $ServersKey $EntriesPath 2>$null
    if ($LASTEXITCODE -eq 0 -and $out) { return [string]$out }
    return $null
}

function Invoke-Merge([string]$Label, [string]$ConfigPath, [string]$ServersKey, [switch]$VscodeStdio) {
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) {
        throw "Python is required to merge MCP config safely. Install Python 3 and re-run."
    }
    $entriesForMerge = Join-Path $env:TEMP ("hardened-jira-mcp-entries-merge-{0}.json" -f [guid]::NewGuid().ToString("N"))
    Copy-Item -Force $tmpEntriesBase $entriesForMerge
    try {
        $synced = Sync-SiblingEnv -ConfigPath $ConfigPath -ServersKey $ServersKey -EntriesPath $entriesForMerge
        if ($synced) {
            Write-Info ("Also syncing shared Jira env on existing: {0}" -f ($synced -replace ',', ', '))
        }
        $merge = Join-Path $Root "scripts\merge-mcp.py"
        $argsList = @(
            $merge,
            "--config", $ConfigPath,
            "--servers-key", $ServersKey,
            "--entries", $entriesForMerge
        )
        if ($VscodeStdio) { $argsList += "--vscode-stdio" }
        & $py.Source @argsList
        if ($LASTEXITCODE -ne 0) { throw "merge-mcp.py failed for $ConfigPath" }
        Write-Ok "$Label config updated"
    } finally {
        Remove-Item -Force $entriesForMerge -ErrorAction SilentlyContinue
    }
}

try {
    if ($installCursor) {
        $cursorMcp = Join-Path $env:USERPROFILE ".cursor\mcp.json"
        Write-Info "Cursor ($cursorMcp)"
        New-Item -ItemType Directory -Force -Path (Split-Path $cursorMcp) | Out-Null
        Invoke-Merge -Label "Cursor" -ConfigPath $cursorMcp -ServersKey "mcpServers"
    }

    if ($installClaude) {
        $claudeJson = Join-Path $env:USERPROFILE ".claude.json"
        Write-Info "Claude Code ($claudeJson)"
        Invoke-Merge -Label "Claude Code" -ConfigPath $claudeJson -ServersKey "mcpServers"
    }

    if ($installVscode) {
        $vscodeMcp = Join-Path $env:APPDATA "Code\User\mcp.json"
        Write-Info "VS Code ($vscodeMcp)"
        New-Item -ItemType Directory -Force -Path (Split-Path $vscodeMcp) | Out-Null
        Invoke-Merge -Label "VS Code" -ConfigPath $vscodeMcp -ServersKey "servers" -VscodeStdio
    }
}
finally {
    Remove-Item -Force $tmpEntriesBase -ErrorAction SilentlyContinue
}

# --- 7. Kontext ---
Show-Step 7 "Kontext (optional, recommended)"
Write-Host "Extra guardrails around agent tool use."
$kontextSummary = "skipped"
if (Read-Confirm "Install/configure Kontext CLI?" "Y") {
    $kontextSummary = "offered"
    Write-Info "Download the signed Windows release from https://github.com/kontext-security/kontext-cli"
    Write-Info "Extract kontext.exe to e.g. %LOCALAPPDATA%\Kontext and add it to PATH."
    Write-Info "Then run: kontext setup"
    Write-Info "Then run: kontext doctor"
    Write-Info "Start in Observe mode; switch to Enforce after a few days of baseline."
    if (Get-Command kontext -ErrorAction SilentlyContinue) {
        Write-Ok "kontext is on PATH"
        if (Read-Confirm "Run 'kontext setup' now?" "N") {
            & kontext setup
        }
        & kontext doctor
        $kontextSummary = "configured"
    } else {
        $kontextSummary = "manual (download)"
    }
} else {
    Write-Info "Skipping Kontext. You can add it later — see docs/guide.md."
}

Show-Summary `
    -ApiUrl $JiraUrl `
    -SiteUrl $JiraSiteUrl `
    -Email $JiraUsername `
    -Filter $JiraProjectsFilter `
    -Profiles ($profileSummary -join " ") `
    -Agents ($agentSummary -join " ") `
    -Kontext $kontextSummary
