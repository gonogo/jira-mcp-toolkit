# hardened-jira-mcp

A private toolkit that lets your coding agents talk to Jira safely on your own machine.

Your API token stays in the Mac Keychain or Windows Credential Manager — not in config files. Jira access runs in a locked-down Docker container with a fixed image version. By default the agent can only search and read tickets. Write access is optional. You can wire this up for Cursor, Claude Code, and/or VS Code, and optionally add [Kontext](https://kontext.security) for extra guardrails.

[Kontext](https://kontext.security) is a security layer for AI coding agents. It watches what tools an agent tries to use (including MCP calls), records decisions, and can block risky actions once you turn on enforce mode. This repo recommends it; setup still works if you skip it. Docs: [quickstart](https://docs.kontext.security/getting-started/quickstart).

This repo stands alone. It does not change any other project.

## Quick start

Before setup, create an Atlassian API token for your account email at [id.atlassian.com → Security → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens). Prefer a scoped, short-lived token without delete or admin rights. You'll paste it when the setup script asks (it goes into the OS key store, not a config file).

Run these from the **repo root** (wherever you cloned this repo — not a fixed path).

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
| `JIRA_URL` | `https://eaflood.atlassian.net` |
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

See **[docs/guide.md](docs/guide.md)** for choosing agents, starting readonly, turning on writes later, using Kontext (observe then enforce), why the Docker image is pinned, and fixing common problems.

## Safety model (short)

1. **No tokens in config files** — the token is read from the OS key store only when the MCP starts  
2. **Only allowed tools** — readonly by default; writes are a separate server you opt into  
3. **Locked-down container** — read-only filesystem, no extra privileges, pinned image digest  
4. **[Kontext](https://kontext.security) is recommended** — watch first, then enforce; you can skip it and still install
