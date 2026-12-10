# hardened-jira-mcp

A private toolkit that lets your coding agents talk to Jira safely on your own machine.

Your **scoped** API token stays in the Mac Keychain or Windows Credential Manager — not in config files. Jira access runs in a locked-down Docker container with a fixed image version. By default the agent can only search and read tickets. Write access is optional. You can wire this up for Cursor, Claude Code, and/or VS Code, and optionally add [Kontext](https://kontext.security) for extra guardrails.

[Kontext](https://kontext.security) is a security layer for AI coding agents. It watches what tools an agent tries to use (including MCP calls), records decisions, and can block risky actions once you turn on enforce mode. This repo recommends it; setup still works if you skip it. Docs: [quickstart](https://docs.kontext.security/getting-started/quickstart).

This repo stands alone. It does not change any other project.

## Quick start

1. **Create a scoped Atlassian API token** at [id.atlassian.com → Security → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens) → **Create API token with scopes** → app **Jira**.
   - **Readonly** (default): classic scopes `read:jira-work`, `read:jira-user`
   - **Writes** (optional profile): classic scopes `read:jira-work`, `write:jira-work`, `read:jira-user`
   - Prefer a short expiry. Do **not** grant delete or admin scopes.
2. Run setup from the **repo root**. You'll paste the token when asked (it goes into the OS key store, not a config file). Setup asks for your browser site URL (e.g. `https://eaflood.atlassian.net`), looks up the Cloud ID, stores the **gateway** URL scoped tokens require (`https://api.atlassian.com/ex/jira/<cloudId>`), **verifies** email+token with a live `/myself` call, and keeps `jira` / `jira-readonly` gateway settings in sync if both exist.

Full token steps and troubleshooting: [Scoped API tokens](docs/guide.md#scoped-api-tokens).

**macOS**

```bash
./scripts/macos/setup.sh
```

**Windows** (PowerShell)

```powershell
.\scripts\windows\setup.ps1
```

The setup script is an interactive terminal wizard: Enter keeps defaults; menus pick the tool profile and agents. It downloads the pinned Jira MCP Docker image, saves your token in the OS key store as `jira-mcp-token`, updates each agent’s config (with a timestamped backup), and offers to install Kontext.

Pinned image: `ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b` — see [Why this pinned Docker image](docs/guide.md#why-this-pinned-docker-image) for why that version/digest and how to bump it safely.

## Defaults

Setup prompts for these; values below are the template defaults if you press Enter.

| Setting | Default |
|---|---|
| Site URL (browser) | `https://eaflood.atlassian.net` |
| `JIRA_URL` (written to config) | `https://api.atlassian.com/ex/jira/<cloudId>` (resolved from the site) |
| `JIRA_PROJECTS_FILTER` | `SUB` |
| Readonly tools | `jira_search`, `jira_get_issue` |
| Write tools (opt-in) | plus create / update / comment / transition |

## Layout

```
templates/macos|windows/   Example server entries (no tokens)
scripts/macos/             setup, store-token, run-jira-mcp
scripts/windows/           PowerShell equivalents
scripts/merge-mcp.py       Safely merges into mcp.json / .claude.json
docs/guide.md              Plain-English guide
```

## Docs

See **[docs/guide.md](docs/guide.md)** for scoped tokens and scopes, choosing agents, starting readonly, turning on writes later, using Kontext (observe then enforce), why the Docker image is pinned, and fixing common problems.

## Safety model (short)

1. **No tokens in config files** — the token is read from the OS key store only when the MCP starts  
2. **Scoped tokens + gateway URL** — least-privilege scopes; API calls go through `api.atlassian.com/ex/jira/<cloudId>`  
3. **Only allowed tools** — readonly by default; writes are a separate server you opt into  
4. **Locked-down container** — read-only filesystem, no extra privileges, pinned image digest  
5. **[Kontext](https://kontext.security) is recommended** — watch first, then enforce; you can skip it and still install
