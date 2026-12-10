# Store (or update) the Jira API token in Windows Credential Manager.
$ErrorActionPreference = "Stop"

$Target = if ($env:JIRA_CREDENTIAL_TARGET) { $env:JIRA_CREDENTIAL_TARGET } else { "jira-mcp-token" }

if (-not (Get-Module -ListAvailable -Name CredentialManager)) {
    Write-Host "Installing CredentialManager module for CurrentUser..."
    Install-Module -Name CredentialManager -Scope CurrentUser -Force
}
Import-Module CredentialManager

Write-Host "Paste your scoped Jira API token (from id.atlassian.com). Input is hidden."
$secure = Read-Host -AsSecureString "Scoped API token"
# Trim whitespace/newlines that break Basic auth (common paste footgun).
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
    $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
} finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
}
$plain = $plain.Trim()
if ([string]::IsNullOrWhiteSpace($plain)) {
    throw "Token was empty."
}
$secureTrimmed = ConvertTo-SecureString $plain -AsPlainText -Force
$plain = $null
$cred = New-Object System.Management.Automation.PSCredential ("jira-mcp", $secureTrimmed)
New-StoredCredential -Target $Target -Credentials $cred -Persist LocalMachine | Out-Null

Write-Host "Stored credential target '$Target'."
