# Store (or update) the Jira API token in Docker MCP Toolkit secrets.
# Never writes the token to config files or the repo.
$ErrorActionPreference = "Stop"

$SecretName = if ($env:JIRA_MCP_SECRET_NAME) { $env:JIRA_MCP_SECRET_NAME } else { "jira-mcp-atlassian.api_token" }

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    throw "docker not found. Install Docker Desktop and enable MCP Toolkit."
}
docker mcp version | Out-Null
if ($LASTEXITCODE -ne 0) {
    throw "docker mcp unavailable. Enable MCP Toolkit in Docker Desktop, then re-run."
}

Write-Host "Storing scoped Jira API token as Docker MCP secret '$SecretName'."
Write-Host "Paste the token from id.atlassian.com (Create API token with scopes). Input is hidden."
$secure = Read-Host -AsSecureString "Scoped API token"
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

# docker mcp secret set fails if the Keychain/credential item already exists.
$existing = (& docker mcp secret ls 2>$null | Out-String)
if ($existing -like "*$SecretName*") {
    docker mcp secret rm $SecretName | Out-Null
}

# Write token to stdin without a trailing newline (PowerShell pipes often add one).
$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = "docker"
$psi.Arguments = "mcp secret set $SecretName"
$psi.UseShellExecute = $false
$psi.RedirectStandardInput = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$proc = [System.Diagnostics.Process]::Start($psi)
$proc.StandardInput.Write($plain)
$proc.StandardInput.Close()
$stdout = $proc.StandardOutput.ReadToEnd()
$stderr = $proc.StandardError.ReadToEnd()
$proc.WaitForExit()
$plain = $null
if ($proc.ExitCode -ne 0) {
    if ($stdout) { Write-Host $stdout }
    if ($stderr) { Write-Host $stderr }
    throw "docker mcp secret set failed."
}
if ($stdout) { Write-Host $stdout.TrimEnd() }

Write-Host "Stored ($SecretName). Injected only into the MCP gateway → container boundary."
