# Interactive setup for hardened-jira-mcp on Windows.
$ErrorActionPreference = "Stop"

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b" }
$DefaultUrl = "https://eaflood.atlassian.net"
$DefaultFilter = "SUB"
$ReadonlyTools = "jira_search,jira_get_issue"
$WriteTools = "jira_search,jira_get_issue,jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue"

Write-Host "=== hardened-jira-mcp setup (Windows) ==="
Write-Host "Repo: $Root"
Write-Host ""

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "Docker is required. Install Docker Desktop, then re-run this script."
}
try {
    docker info | Out-Null
} catch {
    throw "Docker is installed but not running. Start Docker Desktop, then re-run."
}

Write-Host "Pulling pinned image: $Image"
docker pull $Image
Write-Host ""

Write-Host "Press Enter to keep a value shown in [brackets]."
Write-Host ""
Write-Host "Jira site URL — the address in your browser when using Jira"
Write-Host "(e.g. https://yourcompany.atlassian.net)."
Write-Host "Press Enter to use the default below."
$JiraUrl = Read-Host "Jira site URL [$DefaultUrl]"
if ([string]::IsNullOrWhiteSpace($JiraUrl)) { $JiraUrl = $DefaultUrl }

Write-Host ""
Write-Host "Jira email — the Atlassian account that owns the API token."
Write-Host "Required; there is no default."
$JiraUsername = Read-Host "Jira email (API token owner)"
if ([string]::IsNullOrWhiteSpace($JiraUsername)) {
    throw "Email is required."
}

Write-Host ""
Write-Host "Projects filter — comma-separated Jira project keys the assistant may"
Write-Host "access (the ticket prefix, e.g. SUB in SUB-123). Press Enter to use the default."
$JiraProjectsFilter = Read-Host "Jira projects filter [$DefaultFilter]"
if ([string]::IsNullOrWhiteSpace($JiraProjectsFilter)) { $JiraProjectsFilter = $DefaultFilter }
Write-Host ""

if (-not (Get-Module -ListAvailable -Name CredentialManager)) {
    Write-Host "Installing CredentialManager module for CurrentUser..."
    Install-Module -Name CredentialManager -Scope CurrentUser -Force
}
Import-Module CredentialManager

$existing = Get-StoredCredential -Target "jira-mcp-token" -ErrorAction SilentlyContinue
if ($existing) {
    Write-Host "A Jira API token is already stored in Credential Manager as jira-mcp-token."
    Write-Host "Press Enter to keep it (default: No = keep). Type y to replace it."
    $replace = Read-Host "Credential Manager already has jira-mcp-token. Replace it? [y/N]"
    if ($replace -match '^[Yy]$') {
        & (Join-Path $Root "scripts\windows\store-token.ps1")
    } else {
        Write-Host "Keeping existing credential."
    }
} else {
    Write-Host "Next you'll paste your Jira API token. It is stored only in Credential"
    Write-Host "Manager (not in config files). Enter it as the password when prompted."
    & (Join-Path $Root "scripts\windows\store-token.ps1")
}
Write-Host ""

Write-Host "Tool profile — which Jira actions the assistant may use."
Write-Host "Press Enter for 1 (readonly; recommended to start)."
Write-Host "  1) jira-readonly (default) — search + get issue only"
Write-Host "  2) jira — adds create/update/comment/transition"
Write-Host "  3) both"
$profileChoice = Read-Host "Choice [1]"
if ([string]::IsNullOrWhiteSpace($profileChoice)) { $profileChoice = "1" }
$installReadonly = $false
$installWrite = $false
switch ($profileChoice) {
    "1" { $installReadonly = $true }
    "2" { $installWrite = $true }
    "3" { $installReadonly = $true; $installWrite = $true }
    default { throw "Invalid choice." }
}
Write-Host ""

Write-Host "Agents — which AI apps should get this MCP config."
Write-Host "Enter a comma-separated list, or press Enter for cursor only."
Write-Host "  cursor, claude, vscode"
$agentsRaw = Read-Host "Agents [cursor]"
if ([string]::IsNullOrWhiteSpace($agentsRaw)) { $agentsRaw = "cursor" }
$agentsRaw = $agentsRaw.ToLowerInvariant()
$installCursor = $false
$installClaude = $false
$installVscode = $false
foreach ($part in ($agentsRaw -split ",")) {
    $a = $part.Trim()
    switch ($a) {
        "cursor" { $installCursor = $true }
        "claude" { $installClaude = $true }
        "claude-code" { $installClaude = $true }
        "claude_code" { $installClaude = $true }
        "vscode" { $installVscode = $true }
        "vs-code" { $installVscode = $true }
        "code" { $installVscode = $true }
        default { throw "Unknown agent: $a" }
    }
}
if (-not ($installCursor -or $installClaude -or $installVscode)) {
    throw "Select at least one agent."
}
Write-Host ""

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

$tmpEntries = Join-Path $env:TEMP ("hardened-jira-mcp-entries-{0}.json" -f [guid]::NewGuid().ToString("N"))
ConvertTo-Json -InputObject $entries -Depth 8 | Set-Content -Path $tmpEntries -Encoding UTF8

function Invoke-Merge([string]$ConfigPath, [string]$ServersKey, [switch]$VscodeStdio) {
    $py = Get-Command python -ErrorAction SilentlyContinue
    if (-not $py) { $py = Get-Command python3 -ErrorAction SilentlyContinue }
    if (-not $py) {
        throw "Python is required to merge MCP config safely. Install Python 3 and re-run."
    }
    $merge = Join-Path $Root "scripts\merge-mcp.py"
    $argsList = @(
        $merge,
        "--config", $ConfigPath,
        "--servers-key", $ServersKey,
        "--entries", $tmpEntries
    )
    if ($VscodeStdio) { $argsList += "--vscode-stdio" }
    & $py.Source @argsList
    if ($LASTEXITCODE -ne 0) { throw "merge-mcp.py failed for $ConfigPath" }
}

try {
    if ($installCursor) {
        $cursorMcp = Join-Path $env:USERPROFILE ".cursor\mcp.json"
        Write-Host "--- Cursor ($cursorMcp) ---"
        New-Item -ItemType Directory -Force -Path (Split-Path $cursorMcp) | Out-Null
        Invoke-Merge -ConfigPath $cursorMcp -ServersKey "mcpServers"
    }

    if ($installClaude) {
        $claudeJson = Join-Path $env:USERPROFILE ".claude.json"
        Write-Host "--- Claude Code ($claudeJson user mcpServers) ---"
        Invoke-Merge -ConfigPath $claudeJson -ServersKey "mcpServers"
    }

    if ($installVscode) {
        $vscodeMcp = Join-Path $env:APPDATA "Code\User\mcp.json"
        Write-Host "--- VS Code ($vscodeMcp) ---"
        New-Item -ItemType Directory -Force -Path (Split-Path $vscodeMcp) | Out-Null
        Invoke-Merge -ConfigPath $vscodeMcp -ServersKey "servers" -VscodeStdio
    }
}
finally {
    Remove-Item -Force $tmpEntries -ErrorAction SilentlyContinue
}

Write-Host ""
Write-Host "Kontext (optional, recommended) — extra guardrails around agent tool use."
Write-Host "Press Enter to install/configure it (default: Yes). Type n to skip."
$kontext = Read-Host "Install/configure Kontext CLI? (recommended) [Y/n]"
if ([string]::IsNullOrWhiteSpace($kontext)) { $kontext = "Y" }
if ($kontext -match '^[Yy]$') {
    Write-Host "Download the signed Windows release from https://github.com/kontext-security/kontext-cli"
    Write-Host "Extract kontext.exe to e.g. %LOCALAPPDATA%\Kontext and add it to PATH."
    Write-Host "Then run: kontext setup"
    Write-Host "Then run: kontext doctor"
    Write-Host "Start in Observe mode; switch to Enforce after a few days of baseline."
    if (Get-Command kontext -ErrorAction SilentlyContinue) {
        Write-Host "Press Enter to skip running setup now (default: No). Type y to run it."
        $runSetup = Read-Host "kontext found on PATH. Run 'kontext setup' now? [y/N]"
        if ($runSetup -match '^[Yy]$') {
            & kontext setup
        }
        & kontext doctor
    }
} else {
    Write-Host "Skipping Kontext. You can add it later — see docs/guide.md."
}

Write-Host ""
Write-Host "=== Setup complete ==="
Write-Host "Restart selected agents so they reload MCP config."
Write-Host "Default profile is readonly. Writes use the 'jira' server when installed."
Write-Host "Verify: no token in mcp.json; agent lists only enabled Jira tools."
Write-Host "Guide: $(Join-Path $Root 'docs\guide.md')"
