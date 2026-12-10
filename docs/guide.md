# Hardened Jira MCP — plain-English guide

This repo sets up a **local** Jira MCP server for Cursor, Claude Code, and/or VS Code. Your Atlassian API token lives in the OS key store (macOS Keychain or Windows Credential Manager), not in `mcp.json`. The MCP process runs in a locked-down Docker container with a pinned image and a short allowlist of tools.

## What you get

| Piece | What it does |
|---|---|
| `jira-readonly` (default) | Search and open issues only |
| `jira` (opt-in) | Also create/update issues, comment, and transition |
| OS key store | Holds `jira-mcp-token` — never written into config files |
| Docker | Runs `ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b` read-only, no extra capabilities |
| Kontext (recommended) | Optional policy layer: observe first, then enforce |

Setup prompts for site URL and project filter. Templates default to:

- Site: `https://eaflood.atlassian.net`
- Projects filter: `SUB`

Override those at install time if your site differs.

## Before you start

1. Install **Docker Desktop** and make sure it is running.
2. Create an Atlassian **API token** for your email (scoped, short-lived if your org allows). Prefer scopes without delete/admin rights.
3. Have your Jira **site URL** and **email**.

You do **not** need to change any other project repos. This is a standalone personal tool.

## Install (macOS)

From the **repo root** (wherever you cloned this repo):

```bash
./scripts/macos/setup.sh
```

The script will:

1. Pull the pinned Docker image  
2. Ask for site URL, email, and project filter  
3. Store (or keep) the token in Keychain as `jira-mcp-token`  
4. Let you pick **readonly**, **writes**, or **both**  
5. Let you pick agents: **cursor**, **claude**, **vscode** (any combination)  
6. Back up each selected config file, then merge only the Jira server keys  
7. Offer **Kontext** install (recommended, not required)

Restart the agents you configured so they reload MCP.

## Install (Windows)

In PowerShell, from the **repo root** (wherever you cloned this repo):

```powershell
.\scripts\windows\setup.ps1
```

Same flow as macOS, using Windows Credential Manager (`jira-mcp-token`) and Docker Desktop. Python 3 is used only to merge JSON safely.

## Choosing agents

| Agent | Config file | Wrapper key |
|---|---|---|
| Cursor | `~/.cursor/mcp.json` | `mcpServers` |
| Claude Code | `~/.claude.json` (user-wide `mcpServers`) | `mcpServers` |
| VS Code | macOS: `~/Library/Application Support/Code/User/mcp.json` · Windows: `%APPDATA%\Code\User\mcp.json` | `servers` (+ `type: stdio`) |

Shared pieces (Docker image, token, Kontext, profile) run once. Backup + key-scoped merge runs per selected agent. Other MCP servers in those files are left alone.

## Readonly first, writes opt-in

Start with **jira-readonly**. That is enough for “find this ticket” and “what does SUB-123 say?”

Install the **jira** profile only when you need the agent to create or change issues. Even then:

- Prefer scoped API tokens without delete permissions  
- Keep Kontext on after you leave Observe mode  
- Remember Jira has no recycle bin for deleted issues — this setup does not expose delete tools, but write mistakes still hurt

Re-run setup to add or switch profiles.

## Kontext: Observe, then Enforce

[Kontext](https://kontext.security) is a security product for AI coding agents. It hooks into agents such as Cursor and Claude Code, reviews tool calls (including MCP) before they run, and can allow or block them based on your workspace policies. Start in Observe mode to see what would be blocked; switch to Enforce when you are ready. Docs: [quickstart](https://docs.kontext.security/getting-started/quickstart).

Kontext is **recommended**, not a hard gate. Setup works without it.

1. Install and run `kontext setup`, then `kontext doctor`  
2. Leave the workspace in **Observe** for a few days so you can see what would be blocked  
3. Flip policies to **Enforce** when the baseline looks right  

Useful blocks once you enforce: delete-style MCP tools (if any appear elsewhere), bulk issue updates, and shell commands that inspect env vars, Docker internals, or the OS key store.

macOS install (via Homebrew):

```bash
brew install --cask kontext-security/tap/kontext
kontext setup
kontext doctor
```

Windows: download the signed release from the Kontext CLI project, put `kontext.exe` on your PATH, then `kontext setup` and `kontext doctor`.

## Day-to-day use

- Ask the agent to use the **jira-readonly** tools for lookups  
- For writes, use the **jira** server (if installed)  
- On first macOS launch, click **Always Allow** when Keychain asks whether your AI client may read `jira-mcp-token`  
- Tokens are injected into the container at runtime and are not stored in `mcp.json`

## Troubleshooting

| Symptom | What to check |
|---|---|
| Agent has no Jira tools | Restart the agent; confirm the right profile was merged into the right config file |
| “no Keychain item” / credential missing | From repo root: `./scripts/macos/store-token.sh` or `.\scripts\windows\store-token.ps1`, or re-run setup |
| Docker errors | Docker Desktop running? Image pulled? `docker pull ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b` |
| Want to undo a merge | Restore the `.bak.<timestamp>` file next to the config |
| Kontext doctor fails | Re-run `kontext setup`; on macOS after upgrades try `kontext doctor --fix` |
| Token in a config file | That is a bug — remove it, restore from backup if needed, and store the token only in the OS key store |

## Smoke checks after install

1. Open each configured agent’s MCP config: **no API token** appears in plaintext  
2. `docker images` shows `ghcr.io/sooperset/mcp-atlassian` tagged `0.24.8`  
3. In the agent, only the enabled Jira tools appear for that server  
4. If Kontext is installed: `kontext doctor` is healthy  

## Why this pinned Docker image

This repo does **not** use `:latest`. It pins a specific `mcp-atlassian` release **and** its content digest:

`ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b`

### Why `sooperset/mcp-atlassian`

That is the local Atlassian MCP server this toolkit wraps. Running it yourself (instead of a hosted MCP) keeps the API token on your machine, lets you allowlist tools with `ENABLED_TOOLS`, and lets Docker drop privileges (`--read-only`, `--cap-drop=ALL`, `no-new-privileges`).

### Why version `0.24.8`

`0.24.8` was chosen as a known-good **security** release of that server:

- Stay on **0.22.0 or newer** at minimum — earlier versions were affected by SSRF via unvalidated `icon_url` handling ([CVE-2026-77245](https://www.cve.org/CVERecord?id=CVE-2026-77245) / [GHSA-6rrj-86cw-gg9j](https://github.com/sooperset/mcp-atlassian/security/advisories/GHSA-6rrj-86cw-gg9j)).
- Prefer **0.24.8 or newer** — the [v0.24.8 release](https://github.com/sooperset/mcp-atlassian/releases/tag/v0.24.8) also ships fixes for several later advisories (Markdown/storage handling, proxy path guards, project-filter bypass paths, transport session binding, and related issues).

Do not move to a newer tag just because it exists. Treat upgrades as deliberate security or compatibility changes.

### Why the `@sha256:…` digest

A version tag alone can be moved or rebuilt. Pinning the digest locks the exact image bytes that were pulled and verified when this repo was set up, so every install gets the same container contents until you intentionally change the pin.

### When to update the pin

Update when **any** of these are true:

- A new upstream security advisory affects your current pin  
- You need a bugfix or Atlassian API change that only exists in a newer release  
- Your org sets a higher minimum version than this repo’s pin  

Do **not** update casually for “newest,” and never switch the scripts to `:latest`.

### How to update safely

1. Read the [mcp-atlassian releases](https://github.com/sooperset/mcp-atlassian/releases) and security advisories for the candidate version. Confirm it is still ≥ 0.22.0 (and ideally ≥ 0.24.8’s fix set unless you have a strong reason otherwise).
2. From a machine with Docker, pull by **tag only** first and capture the digest Docker resolved:

   ```bash
   docker pull ghcr.io/sooperset/mcp-atlassian:NEW_VERSION
   docker image inspect "ghcr.io/sooperset/mcp-atlassian:NEW_VERSION" --format '{{index .RepoDigests 0}}'
   ```

   Use the `repo@sha256:…` value that inspect prints (or combine `NEW_VERSION@sha256:…` yourself). Prefer pulling from an account/network you trust; do not paste digests from untrusted chat or random mirrors.
3. Replace the old `tag@sha256:…` string **everywhere** it appears in this repo:
   - `scripts/macos/setup.sh`, `scripts/macos/run-jira-mcp.sh`, `scripts/smoke-verify.sh`
   - `scripts/windows/setup.ps1`, `scripts/windows/run-jira-mcp.ps1`, `scripts/windows/smoke-verify.ps1`
   - `templates/macos/*.json`, `templates/windows/*.json`
   - `README.md`, `docs/guide.md` (this section and the troubleshooting / what-you-get rows)
4. Re-run setup from the **repo root** so agent configs pick up the new `MCP_ATLASSIAN_IMAGE` value (setup merges with a timestamped backup).
5. Run the smoke script (`./scripts/smoke-verify.sh` or `.\scripts\windows\smoke-verify.ps1`), then restart each configured agent and confirm readonly (and write, if installed) tools still work against a low-risk ticket.
6. Commit the pin change as its own change so you can revert if the new image misbehaves.

If you only need a temporary try-out, you can set `MCP_ATLASSIAN_IMAGE` in the environment for setup / run scripts — but put a digest-backed value into the repo before treating it as the new default.

## Out of scope (by design)

- Editing other application repos  
- Hosted Atlassian Rovo / OAuth allowlisting  
- Custom Kontext policy YAML beyond Observe → Enforce guidance  
- Non-site URL / custom auth schemes (v1 is site URL + email + API token)
