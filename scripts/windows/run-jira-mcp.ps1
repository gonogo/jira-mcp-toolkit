# Resolve jira-mcp-token from Windows Credential Manager and launch pinned mcp-atlassian.
# Intended as the MCP stdio command — no token is written to disk.
$ErrorActionPreference = "Stop"

$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b" }
$Target = if ($env:JIRA_CREDENTIAL_TARGET) { $env:JIRA_CREDENTIAL_TARGET } else { "jira-mcp-token" }

if ([string]::IsNullOrWhiteSpace($env:JIRA_URL) -or
    [string]::IsNullOrWhiteSpace($env:JIRA_USERNAME) -or
    [string]::IsNullOrWhiteSpace($env:ENABLED_TOOLS)) {
    Write-Error "hardened-jira-mcp: JIRA_URL, JIRA_USERNAME, and ENABLED_TOOLS must be set in the MCP env block."
}

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Error "hardened-jira-mcp: docker not found on PATH."
}

try {
    Import-Module CredentialManager -ErrorAction Stop
} catch {
    Write-Error "hardened-jira-mcp: CredentialManager module missing. Run scripts/windows/setup.ps1 first."
}

$stored = Get-StoredCredential -Target $Target
if (-not $stored) {
    Write-Error "hardened-jira-mcp: no Credential Manager entry '$Target'. Run scripts/windows/setup.ps1 (or store-token.ps1) first."
}

try {
    $env:JIRA_API_TOKEN = $stored.GetNetworkCredential().Password.Trim()
    & docker run --rm -i `
        --read-only `
        --tmpfs /tmp `
        --cap-drop=ALL `
        --security-opt=no-new-privileges `
        -e JIRA_URL `
        -e JIRA_USERNAME `
        -e JIRA_API_TOKEN `
        -e ENABLED_TOOLS `
        -e JIRA_PROJECTS_FILTER `
        $Image
    exit $LASTEXITCODE
}
finally {
    Remove-Item Env:\JIRA_API_TOKEN -ErrorAction SilentlyContinue
}
