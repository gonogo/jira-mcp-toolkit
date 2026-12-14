# Agent / maintainer notes

## Dual platform helpers (keep in sync)

Docker MCP profile setup and MCP JSON merge are implemented twice:

| Job | macOS / shared Python | Windows PowerShell |
|---|---|---|
| Install server YAML + upsert profiles / tool allowlists | [`scripts/configure-docker-mcp.py`](scripts/configure-docker-mcp.py) | [`scripts/windows/configure-docker-mcp.ps1`](scripts/windows/configure-docker-mcp.ps1) |
| Key-scoped merge into agent `mcp.json` / `.claude.json` | [`scripts/merge-mcp.py`](scripts/merge-mcp.py) | [`scripts/windows/Merge-Mcp.ps1`](scripts/windows/Merge-Mcp.ps1) |

When you change any of these, update the counterpart in the **same** change:

- Profile IDs (`jira_readonly`, `jira`) and agent keys (`jira-readonly`, `jira`)
- Server / secret names (`jira-mcp-atlassian`, `jira-mcp-atlassian.api_token`)
- Readonly and write tool allowlists (CSV + per-tool enable lists)
- Merge semantics (backup stamp, key-scoped replace only, optional VS Code `type: stdio`)
- Sibling sync behaviour (refresh the other profile/entry when it already exists)

Windows setup ([`scripts/windows/setup.ps1`](scripts/windows/setup.ps1)) and smoke-verify ([`scripts/windows/smoke-verify.ps1`](scripts/windows/smoke-verify.ps1)) must not gain a Python dependency again. macOS setup ([`scripts/macos/setup.sh`](scripts/macos/setup.sh)) continues to call the Python helpers.
