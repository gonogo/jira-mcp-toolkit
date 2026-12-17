# Interactive setup for jira-mcp-toolkit on Windows (Docker MCP Toolkit).
$ErrorActionPreference = "Stop"

$Root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
$VersionFile = Join-Path $Root "VERSION"
$ToolkitVersion = if (Test-Path $VersionFile) { (Get-Content $VersionFile -Raw).Trim() } else { "unknown" }
$Image = if ($env:MCP_ATLASSIAN_IMAGE) { $env:MCP_ATLASSIAN_IMAGE } else { "ghcr.io/gonogo/mcp-atlassian:embed-attachment@sha256:9031ea1902dba0435a729d79741d822bbf8d03f9604b402a3ac7645b43b2b9e9" }
$ReadonlyTools = "jira_search,jira_get_issue,jira_get_issue_development_info,jira_get_issues_development_info,jira_search_fields,jira_get_project_versions,jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference"
$WriteTools = "jira_search,jira_get_issue,jira_get_issue_development_info,jira_get_issues_development_info,jira_search_fields,jira_get_project_versions,jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference,jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue,jira_embed_attachment,jira_remove_description_media"
$ReadonlyScopes = "read:jira-work, read:jira-user"
$WriteScopes = "read:jira-work, write:jira-work, read:jira-user"
$SecretName = if ($env:JIRA_MCP_SECRET_NAME) { $env:JIRA_MCP_SECRET_NAME } else { "jira-mcp-atlassian.api_token" }
$TotalSteps = 7

$UseColor = $true
if ($env:NO_COLOR) { $UseColor = $false }
if (-not [Environment]::UserInteractive) { $UseColor = $false }

function Write-Color([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Gray, [switch]$NoNewline) {
    if ($UseColor) {
        if ($NoNewline) { Write-Host $Text -ForegroundColor $Color -NoNewline }
        else { Write-Host $Text -ForegroundColor $Color }
    } else {
        if ($NoNewline) { Write-Host $Text -NoNewline }
        else { Write-Host $Text }
    }
}

function Show-Banner {
    Write-Host ""
    Write-Color "┌──────────────────────────────────────────────┐" Cyan
    Write-Color "│  jira-mcp-toolkit setup  (Windows)           │" Cyan
    Write-Color "└──────────────────────────────────────────────┘" Cyan
    Write-Color "Version: v$ToolkitVersion" DarkGray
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

function Write-Ok([string]$Message) { Write-Color "✓ " Green -NoNewline; Write-Host $Message }
function Write-Info([string]$Message) { Write-Color "→ " Cyan -NoNewline; Write-Host $Message }
function Write-Warn([string]$Message) { Write-Color "! " Yellow -NoNewline; Write-Host $Message }
function Write-Err([string]$Message) { Write-Color "✗ " Red -NoNewline; Write-Host $Message }

function Read-Ask([string]$Prompt, [string]$Default = "") {
    $hint = if ($Default) { " [$Default]" } else { "" }
    $reply = Read-Host "${Prompt}${hint}"
    if ([string]::IsNullOrWhiteSpace($reply) -and $Default) { return $Default }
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
        if ($d -ge 1 -and $d -le $Labels.Count) { $selected[$d - 1] = $true }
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
    if ($installWrite) { Write-Host "      $WriteScopes" }
    else { Write-Host "      $ReadonlyScopes" }
    Write-Host "  • Email matches the Atlassian account that owns the token"
    Write-Host "  • API URL is the gateway (setup set: $JiraUrl)"
    Write-Host ("Details: {0}" -f (Join-Path $Root "docs\guide.md#scoped-api-tokens"))
    Write-Host ""
}

function Test-DockerMcpSecretExists {
    $out = & docker mcp secret ls 2>$null
    if ($LASTEXITCODE -ne 0) { return $false }
    return (($out -join "`n") -like "*$SecretName*")
}

function Set-DockerMcpSecret([string]$Token) {
    # docker mcp secret set fails if the secret already exists.
    if (Test-DockerMcpSecretExists) {
        docker mcp secret rm $SecretName | Out-Null
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "docker"
    $psi.Arguments = "mcp secret set $SecretName"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $proc.StandardInput.Write($Token)
    $proc.StandardInput.Close()
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    if ($proc.ExitCode -ne 0) {
        if ($stdout) { Write-Host $stdout }
        if ($stderr) { Write-Host $stderr }
        throw "docker mcp secret set failed."
    }
}

function Read-PromptToken {
    Write-Host "Paste the scoped token (input is hidden)."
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
    return $plain
}

function Test-JiraAuth([string]$Token) {
    $script:VerifyHttp = 0
    if ([string]::IsNullOrWhiteSpace($Token)) {
        Write-Err "No token available for verification."
        return $false
    }
    Write-Info "Checking credentials against $JiraUrl/rest/api/3/myself…"
    Write-Info ("Using provided token (len {0}) with email {1}" -f $Token.Length, $JiraUsername)
    $pair = "{0}:{1}" -f $JiraUsername, $Token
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
            try { $script:VerifyHttp = [int]$ex.Response.StatusCode } catch {}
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

Show-Banner

# --- 1. Docker + MCP Toolkit ---
Show-Step 1 "Docker MCP Toolkit"
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
    Write-Err "Docker is required. Install Docker Desktop, then re-run this script."
    throw "Docker is required."
}
try { docker info | Out-Null } catch {
    Write-Err "Docker is installed but not running. Start Docker Desktop, then re-run."
    throw "Docker is not running."
}
Write-Ok "Docker is available"
docker mcp version | Out-Null
if ($LASTEXITCODE -ne 0) {
    Write-Err "docker mcp is unavailable."
    Write-Err "Enable MCP Toolkit in Docker Desktop (Settings → Beta features / MCP Toolkit),"
    Write-Err "restart Docker Desktop, then re-run setup."
    throw "docker mcp unavailable."
}
$mcpVer = (& docker mcp version 2>$null | Out-String).Trim()
Write-Ok "docker mcp $mcpVer"
Write-Info "Pulling pinned image…"
Write-Color $Image DarkGray
docker pull $Image
Write-Ok "Image ready"

# --- 2. Identity ---
Show-Step 2 "Jira identity"
Write-Host "Jira site URL — copy from the browser address bar while Jira is open."
Write-Host "It looks like https://<your-site>.atlassian.net"
Write-Host "(for example https://yourcompany.atlassian.net)."
Write-Host "Scoped API tokens need the Atlassian gateway URL, so setup looks up"
Write-Host "your Cloud ID from this site and stores that gateway URL in the Docker MCP profile."
while ($true) {
    $JiraSiteUrl = (Read-Ask "Jira site URL").TrimEnd('/')
    if (-not [string]::IsNullOrWhiteSpace($JiraSiteUrl)) { break }
    Write-Warn "Site URL is required."
}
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
Write-Host "Projects filter — comma-separated Jira project keys the assistant may access."
Write-Host "The project key is the ticket prefix (for example SUB in SUB-123)."
Write-Host "Find it on any issue key or in the issue URL, or under Projects in Jira"
Write-Host "(project list / project settings)."
while ($true) {
    $JiraProjectsFilter = Read-Ask "Jira projects filter"
    if (-not [string]::IsNullOrWhiteSpace($JiraProjectsFilter)) { break }
    Write-Warn "At least one project key is required."
}
Write-Ok "Identity set"

# --- 3. Profile ---
Show-Step 3 "Tool profile"
$profileChoice = Read-MenuOne `
    "Which Jira actions may the assistant use? (Enter keeps readonly)" `
    1 `
    @(
        "jira-readonly — search, get issue, Development panel, fields, versions (recommended)",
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
Show-Step 4 "Scoped API token (Docker MCP secret)"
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
Write-Host "The token is stored as Docker MCP secret $SecretName."
Write-Host "The MCP gateway injects it into the container — it never appears in mcp.json."
Write-Host ""

$setupToken = $null

if (Test-DockerMcpSecretExists) {
    Write-Info "Docker MCP secret '$SecretName' already exists."
    if (Read-Confirm "Replace the existing Docker MCP secret?" "Y") {
        $setupToken = Read-PromptToken
        Set-DockerMcpSecret $setupToken
        Write-Ok "Token updated in Docker MCP secrets"
    } else {
        Write-Ok "Keeping existing Docker MCP secret"
        Write-Warn "Cannot re-read Docker MCP secrets for /myself. Paste the token once to verify."
        $setupToken = Read-PromptToken
        Set-DockerMcpSecret $setupToken
        Write-Ok "Token confirmed in Docker MCP secrets"
    }
} else {
    Write-Info "Next you'll paste your scoped Jira API token. It is stored only as a"
    Write-Info "Docker MCP secret (not in config files)."
    $setupToken = Read-PromptToken
    Set-DockerMcpSecret $setupToken
    Write-Ok "Token stored in Docker MCP secrets"
}

Write-Host ""
while ($true) {
    if ([string]::IsNullOrWhiteSpace($setupToken)) {
        Write-Warn "Paste the scoped token to verify against /myself."
        $setupToken = Read-PromptToken
        Set-DockerMcpSecret $setupToken
    }
    if (Test-JiraAuth $setupToken) { break }
    if ($script:VerifyHttp -eq 401 -or $script:VerifyHttp -eq 403) {
        Show-ScopedTokenReminder
        Write-Warn "A successful one-off curl does not update Docker MCP secrets — paste the working token now."
        if (-not (Read-Confirm "Store a new scoped token and retry?" "Y")) {
            $setupToken = $null
            Write-Err "Setup stopped: Jira credentials were not verified."
            throw "Jira credentials were not verified."
        }
        $setupToken = Read-PromptToken
        Set-DockerMcpSecret $setupToken
        Write-Ok "Token updated in Docker MCP secrets"
        continue
    }
    if (-not (Read-Confirm "Retry the credential check?" "Y")) {
        $setupToken = $null
        Write-Err "Setup stopped: could not verify Jira credentials."
        throw "Could not verify Jira credentials."
    }
}
$setupToken = $null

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

# --- 6. Profiles + agent configs ---
Show-Step 6 "Docker MCP profiles + agent configs"

$configureScript = Join-Path $Root "scripts\windows\configure-docker-mcp.ps1"
$mergeScript = Join-Path $Root "scripts\windows\Merge-Mcp.ps1"
$cfgArgs = @{
    RepoRoot        = $Root
    JiraUrl         = $JiraUrl
    JiraUsername    = $JiraUsername
    ProjectsFilter  = $JiraProjectsFilter
    SyncSibling     = $true
}
if ($installReadonly) { $cfgArgs["Readonly"] = $true }
if ($installWrite) { $cfgArgs["Write"] = $true }
Write-Info "Configuring Docker MCP profiles…"
& $configureScript @cfgArgs
Write-Ok "Docker MCP profiles ready"

$entries = @{}
if ($installReadonly) {
    $entries["jira-readonly"] = @{
        command = "docker"
        args    = @("mcp", "gateway", "run", "--profile", "jira_readonly")
    }
}
if ($installWrite) {
    $entries["jira"] = @{
        command = "docker"
        args    = @("mcp", "gateway", "run", "--profile", "jira")
    }
}

function Write-JsonFileUtf8NoBom([string]$Path, $Object) {
    $json = ConvertTo-Json -InputObject $Object -Depth 20
    if (-not $json.EndsWith("`n")) { $json = $json + "`n" }
    $utf8NoBom = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($Path, $json, $utf8NoBom)
}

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

$tmpEntriesBase = Join-Path $env:TEMP ("jira-mcp-toolkit-entries-{0}.json" -f [guid]::NewGuid().ToString("N"))
Write-JsonFileUtf8NoBom -Path $tmpEntriesBase -Object $entries

function Sync-SiblingEntry([string]$ConfigPath, [string]$ServersKey, [string]$EntriesPath) {
    $pair = @{
        "jira-readonly" = @{
            command = "docker"
            args    = @("mcp", "gateway", "run", "--profile", "jira_readonly")
        }
        "jira" = @{
            command = "docker"
            args    = @("mcp", "gateway", "run", "--profile", "jira")
        }
    }
    try {
        $entriesText = [System.IO.File]::ReadAllText($EntriesPath).Trim()
        if (-not $entriesText) { return $null }
        $entriesObj = ConvertTo-HashtableLocal ($entriesText | ConvertFrom-Json)
        if ($entriesObj -isnot [hashtable]) { return $null }
        if (-not (Test-Path -LiteralPath $ConfigPath)) { return $null }
        $configText = [System.IO.File]::ReadAllText($ConfigPath).Trim()
        if (-not $configText) { return $null }
        $configObj = ConvertTo-HashtableLocal ($configText | ConvertFrom-Json)
        if ($configObj -isnot [hashtable]) { return $null }
        $servers = $null
        if ($configObj.ContainsKey($ServersKey)) { $servers = $configObj[$ServersKey] }
        if ($null -eq $servers) { $servers = @{} }
        if ($servers -isnot [hashtable]) { return $null }
        $synced = New-Object System.Collections.Generic.List[string]
        foreach ($name in @($pair.Keys)) {
            if ($entriesObj.ContainsKey($name)) { continue }
            if (-not $servers.ContainsKey($name)) { continue }
            $sibling = $servers[$name]
            if ($sibling -isnot [hashtable]) { continue }
            $entriesObj[$name] = $pair[$name]
            $synced.Add($name) | Out-Null
        }
        if ($synced.Count -eq 0) { return $null }
        Write-JsonFileUtf8NoBom -Path $EntriesPath -Object $entriesObj
        return ($synced -join ",")
    } catch {
        return $null
    }
}

function Invoke-Merge([string]$Label, [string]$ConfigPath, [string]$ServersKey, [switch]$VscodeStdio) {
    $entriesForMerge = Join-Path $env:TEMP ("jira-mcp-toolkit-entries-merge-{0}.json" -f [guid]::NewGuid().ToString("N"))
    Copy-Item -Force $tmpEntriesBase $entriesForMerge
    try {
        $synced = Sync-SiblingEntry -ConfigPath $ConfigPath -ServersKey $ServersKey -EntriesPath $entriesForMerge
        if ($synced) {
            Write-Info ("Also syncing sibling agent entry: {0}" -f ($synced -replace ',', ', '))
        }
        $mergeArgs = @{
            Config     = $ConfigPath
            ServersKey = $ServersKey
            Entries    = $entriesForMerge
        }
        if ($VscodeStdio) { $mergeArgs["VscodeStdio"] = $true }
        & $mergeScript @mergeArgs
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
    Write-Info "Block docker inspect/exec and secret-inspection shell commands in Enforce."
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
