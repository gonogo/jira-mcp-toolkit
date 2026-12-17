# Install the hardened Jira MCP server YAML and upsert Docker MCP profiles.
# Windows PowerShell counterpart of scripts/configure-docker-mcp.py — keep in sync.
#
# Usage:
#   .\configure-docker-mcp.ps1 -RepoRoot PATH -JiraUrl URL -JiraUsername EMAIL `
#     -ProjectsFilter KEYS [-Readonly] [-Write] [-SyncSibling]
#
# Profile IDs (Docker MCP): jira_readonly, jira
# Agent mcp.json keys stay: jira-readonly, jira

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$RepoRoot,
    [Parameter(Mandatory = $true)][string]$JiraUrl,
    [Parameter(Mandatory = $true)][string]$JiraUsername,
    [Parameter(Mandatory = $true)][string]$ProjectsFilter,
    [switch]$Readonly,
    [switch]$Write,
    [switch]$SyncSibling
)

$ErrorActionPreference = "Stop"

$ServerName = "jira-mcp-atlassian"
$ServerYamlName = "jira-mcp-atlassian.yaml"
$SecretName = "jira-mcp-atlassian.api_token"

$ReadonlyTools = (
    "jira_search,jira_get_issue," +
    "jira_get_issue_development_info,jira_get_issues_development_info," +
    "jira_search_fields,jira_get_project_versions," +
    "jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference"
)
$WriteTools = (
    "jira_search,jira_get_issue," +
    "jira_get_issue_development_info,jira_get_issues_development_info," +
    "jira_search_fields,jira_get_project_versions," +
    "jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference," +
    "jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue," +
    "jira_embed_attachment,jira_remove_description_media"
)

$ReadonlyToolNames = @(
    "jira_search",
    "jira_get_issue",
    "jira_get_issue_development_info",
    "jira_get_issues_development_info",
    "jira_search_fields",
    "jira_get_project_versions",
    "jira_download_attachments",
    "jira_get_issue_images",
    "jira_get_attachment_reference"
)
$WriteToolNames = @(
    "jira_search",
    "jira_get_issue",
    "jira_get_issue_development_info",
    "jira_get_issues_development_info",
    "jira_search_fields",
    "jira_get_project_versions",
    "jira_download_attachments",
    "jira_get_issue_images",
    "jira_get_attachment_reference",
    "jira_create_issue",
    "jira_update_issue",
    "jira_add_comment",
    "jira_transition_issue",
    "jira_embed_attachment",
    "jira_remove_description_media"
)

# Docker MCP profile id -> agent key, tools csv, tool name list
$Profiles = @{
    "jira_readonly" = @{
        AgentKey  = "jira-readonly"
        ToolsCsv  = $ReadonlyTools
        ToolNames = $ReadonlyToolNames
    }
    "jira" = @{
        AgentKey  = "jira"
        ToolsCsv  = $WriteTools
        ToolNames = $WriteToolNames
    }
}

function Invoke-DockerCmd {
    param(
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$Check
    )
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $raw = & docker @Arguments 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    $text = @($raw | ForEach-Object { "$_" }) -join "`n"
    if ($null -eq $text) { $text = "" }
    if ($Check -and $code -ne 0) {
        throw ("docker {0} failed (exit {1}): {2}" -f ($Arguments -join " "), $code, $text.Trim())
    }
    return [pscustomobject]@{
        ExitCode = $code
        StdOut   = $text
        StdErr   = ""
    }
}

function Require-DockerMcp {
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw "docker not found. Install Docker Desktop, enable MCP Toolkit, then re-run."
    }
    $proc = Invoke-DockerCmd -Arguments @("mcp", "version")
    if ($proc.ExitCode -ne 0) {
        $detail = ($proc.StdErr + $proc.StdOut).Trim()
        throw ("docker mcp is unavailable. In Docker Desktop enable MCP Toolkit " +
            "(Settings → Beta features / MCP Toolkit), restart Docker, then re-run.`n{0}" -f $detail)
    }
}

function Get-CatalogsDir {
    return (Join-Path $env:USERPROFILE ".docker\mcp\catalogs")
}

function Install-ServerYaml {
    param([Parameter(Mandatory = $true)][string]$Root)
    $src = Join-Path $Root "templates\docker-mcp\$ServerYamlName"
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Missing server YAML: $src"
    }
    $destDir = Get-CatalogsDir
    New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    $dest = Join-Path $destDir $ServerYamlName
    Copy-Item -Force -LiteralPath $src -Destination $dest
    Write-Host "Installed server YAML: $dest"
    return $dest
}

function Test-ProfileExists {
    param([Parameter(Mandatory = $true)][string]$ProfileId)
    $proc = Invoke-DockerCmd -Arguments @("mcp", "profile", "list")
    if ($proc.ExitCode -ne 0) { return $false }
    foreach ($line in ($proc.StdOut -split "`r?`n")) {
        $parts = $line -split "\s+"
        if ($parts.Count -gt 0 -and $parts[0] -eq $ProfileId) { return $true }
    }
    return $false
}

function Ensure-Profile {
    param([Parameter(Mandatory = $true)][string]$ProfileId)
    if (Test-ProfileExists -ProfileId $ProfileId) {
        Write-Host "Profile exists: $ProfileId"
        return
    }
    Invoke-DockerCmd -Arguments @("mcp", "profile", "create", "--name", $ProfileId) -Check | Out-Null
    Write-Host "Created profile: $ProfileId"
}

function Ensure-ServerOnProfile {
    param([Parameter(Mandatory = $true)][string]$ProfileId)
    # file:// relative names resolve under ~/.docker/mcp/catalogs/
    $proc = Invoke-DockerCmd -Arguments @(
        "mcp", "profile", "server", "add", $ProfileId,
        "--server", ("file://{0}" -f $ServerYamlName)
    )
    $out = ($proc.StdOut + $proc.StdErr)
    if ($proc.ExitCode -ne 0 -and $out.ToLowerInvariant().Contains("not found")) {
        throw ("Failed to add server to {0}:`n{1}" -f $ProfileId, $out)
    }
    if ($out.Trim()) { Write-Host $out.Trim() }
    Write-Host ("Server {0} on profile {1}" -f $ServerName, $ProfileId)
}

function Set-ProfileConfig {
    param(
        [Parameter(Mandatory = $true)][string]$ProfileId,
        [Parameter(Mandatory = $true)][string]$JiraUrlValue,
        [Parameter(Mandatory = $true)][string]$JiraUsernameValue,
        [Parameter(Mandatory = $true)][string]$ProjectsFilterValue,
        [Parameter(Mandatory = $true)][string]$EnabledTools
    )
    $proc = Invoke-DockerCmd -Arguments @(
        "mcp", "profile", "config", $ProfileId,
        "--set", ("{0}.jira_url={1}" -f $ServerName, $JiraUrlValue),
        "--set", ("{0}.jira_username={1}" -f $ServerName, $JiraUsernameValue),
        "--set", ("{0}.projects_filter={1}" -f $ServerName, $ProjectsFilterValue),
        "--set", ("{0}.enabled_tools={1}" -f $ServerName, $EnabledTools)
    ) -Check
    if ($proc.StdOut.Trim()) { Write-Host $proc.StdOut.Trim() }
    Write-Host "Configured $ProfileId"
}

function Set-ProfileTools {
    param(
        [Parameter(Mandatory = $true)][string]$ProfileId,
        [Parameter(Mandatory = $true)][string[]]$ToolNames
    )
    # Start from a clean allowlist for this server.
    Invoke-DockerCmd -Arguments @(
        "mcp", "profile", "tools", $ProfileId, "--disable-all", $ServerName
    ) | Out-Null
    $enableArgs = [System.Collections.Generic.List[string]]@(
        "mcp", "profile", "tools", $ProfileId
    )
    foreach ($name in $ToolNames) {
        $enableArgs.Add("--enable")
        $enableArgs.Add(("{0}.{1}" -f $ServerName, $name))
    }
    $proc = Invoke-DockerCmd -Arguments $enableArgs.ToArray() -Check
    if ($proc.StdOut.Trim()) { Write-Host $proc.StdOut.Trim() }
    Write-Host ("Tool allowlist on {0}: {1}" -f $ProfileId, ($ToolNames -join ", "))
}

function Disable-DynamicTools {
    $proc = Invoke-DockerCmd -Arguments @("mcp", "feature", "disable", "dynamic-tools")
    $out = ($proc.StdOut + $proc.StdErr).Trim()
    if ($out) { Write-Host $out }
    else { Write-Host "Ensured experimental feature dynamic-tools is disabled" }
}

function Sync-SharedConfig {
    param(
        [Parameter(Mandatory = $true)][string]$JiraUrlValue,
        [Parameter(Mandatory = $true)][string]$JiraUsernameValue,
        [Parameter(Mandatory = $true)][string]$ProjectsFilterValue,
        [Parameter(Mandatory = $true)][hashtable]$Skip
    )
    $synced = New-Object System.Collections.Generic.List[string]
    foreach ($profileId in @("jira_readonly", "jira")) {
        if ($Skip.ContainsKey($profileId)) { continue }
        if (-not (Test-ProfileExists -ProfileId $profileId)) { continue }
        $meta = $Profiles[$profileId]
        Ensure-ServerOnProfile -ProfileId $profileId
        Set-ProfileConfig -ProfileId $profileId `
            -JiraUrlValue $JiraUrlValue `
            -JiraUsernameValue $JiraUsernameValue `
            -ProjectsFilterValue $ProjectsFilterValue `
            -EnabledTools $meta.ToolsCsv
        Set-ProfileTools -ProfileId $profileId -ToolNames $meta.ToolNames
        $synced.Add($profileId) | Out-Null
    }
    return $synced
}

if (-not $Readonly -and -not $Write) {
    throw "Specify -Readonly and/or -Write"
}

$resolvedRoot = (Resolve-Path -LiteralPath $RepoRoot).Path
Require-DockerMcp
Install-ServerYaml -Root $resolvedRoot | Out-Null
Disable-DynamicTools

$selected = @{}
if ($Readonly) { $selected["jira_readonly"] = $true }
if ($Write) { $selected["jira"] = $true }

foreach ($profileId in @($selected.Keys)) {
    $meta = $Profiles[$profileId]
    Ensure-Profile -ProfileId $profileId
    Ensure-ServerOnProfile -ProfileId $profileId
    Set-ProfileConfig -ProfileId $profileId `
        -JiraUrlValue $JiraUrl `
        -JiraUsernameValue $JiraUsername `
        -ProjectsFilterValue $ProjectsFilter `
        -EnabledTools $meta.ToolsCsv
    Set-ProfileTools -ProfileId $profileId -ToolNames $meta.ToolNames
}

if ($SyncSibling) {
    $synced = Sync-SharedConfig `
        -JiraUrlValue $JiraUrl `
        -JiraUsernameValue $JiraUsername `
        -ProjectsFilterValue $ProjectsFilter `
        -Skip $selected
    if ($synced.Count -gt 0) {
        Write-Host ("Synced sibling profile(s): {0}" -f ($synced -join ", "))
    }
}

Write-Host ("Secret name (set separately): {0}" -f $SecretName)
