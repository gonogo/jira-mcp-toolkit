# hardened-jira-mcp

Personal, private setup for a **hardened local Jira MCP**: OS key storage, pinned `mcp-atlassian` in locked-down Docker, readonly-by-default tools, multi-agent install (Cursor / Claude Code / VS Code), and optional Kontext.

This repo is **standalone**. It does not modify other project repositories.

## Quick start

**macOS**

```bash
./scripts/macos/setup.sh
```

**Windows** (PowerShell)

```powershell
.\scripts\windows\setup.ps1
```

Setup will pull `ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b`, store `jira-mcp-token` in Keychain / Credential Manager, ask which agent(s) and which tool profile to install, merge into each client config with a timestamped backup, and offer Kontext.

## Defaults (EPR / eaflood)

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
scripts/merge-mcp.py       Key-scoped mcp.json / .claude.json merge
docs/guide.md              Plain-English guide
```

## Docs

Read **[docs/guide.md](docs/guide.md)** for agent choice, readonly-first workflow, writes opt-in, Kontext Observe → Enforce, and troubleshooting.

## Safety model (short)

1. **No plaintext tokens** in MCP config — runtime resolve from the OS key store  
2. **Tool allowlist** via `ENABLED_TOOLS` — readonly default; writes are a separate server  
3. **Hardened container** — `--read-only`, `--cap-drop=ALL`, `no-new-privileges`, pinned image tag  
4. **Kontext recommended** — observe first, enforce when ready (not required to install)
