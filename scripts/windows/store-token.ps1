# Store (or update) the Jira API token in Windows Credential Manager.
$ErrorActionPreference = "Stop"

$Target = if ($env:JIRA_CREDENTIAL_TARGET) { $env:JIRA_CREDENTIAL_TARGET } else { "jira-mcp-token" }

if (-not (Get-Module -ListAvailable -Name CredentialManager)) {
    Write-Host "Installing CredentialManager module for CurrentUser..."
    Install-Module -Name CredentialManager -Scope CurrentUser -Force
}
Import-Module CredentialManager

$cred = Get-Credential -UserName "jira-mcp" -Message "Paste your Jira API Token as the password"
New-StoredCredential -Target $Target -Credentials $cred -Persist LocalMachine | Out-Null

Write-Host "Stored credential target '$Target'."
