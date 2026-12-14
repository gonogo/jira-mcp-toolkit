# Changelog

All notable changes to this toolkit are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.0] - 2026-12-14

### Added

- Readonly profile now allowlists Development panel tools (`jira_get_issue_development_info`, `jira_get_issues_development_info`) plus `jira_search_fields` and `jira_get_project_versions`. Write profile includes the same read tools as a superset. Existing installs must re-run setup (or `configure-docker-mcp.py` / `scripts/windows/configure-docker-mcp.ps1`) to refresh local Docker MCP allowlists.
- Windows setup and smoke-verify no longer require Python; Docker MCP configure and MCP JSON merge run as native PowerShell helpers under `scripts/windows/`.

### Notes

- Smoke: `jira_readonly` dry-run lists six tools; `jira_search_fields` and `jira_get_project_versions` succeed. `/rest/dev-status` may still 401 with scoped gateway tokens — see guide “Development panel and scoped tokens”.
- macOS setup still needs Python 3; keep the Python and PowerShell helpers in step (see `AGENTS.md`).

## [1.0.0] - 2026-12-11

First supported greenfield release for other users.

### Added

- Interactive setup for macOS and Windows that configures Docker MCP Toolkit secrets, profiles, and agent configs.
- Default read-only profile (`jira-readonly` / `jira_readonly`) with optional write profile (`jira`).
- Scoped Atlassian API token auth via the Atlassian gateway URL (`https://api.atlassian.com/ex/jira/<cloudId>`).
- Docker MCP secret `jira-mcp-atlassian.api_token` (token never stored in agent config files).
- Digest-pinned `sooperset/mcp-atlassian` image:
  `ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b`
- Optional Kontext install during setup.
- Post-setup smoke-verify scripts for macOS and Windows.

[Unreleased]: https://github.com/gonogo/jira-mcp-toolkit/compare/v1.1.0...HEAD
[1.1.0]: https://github.com/gonogo/jira-mcp-toolkit/releases/tag/v1.1.0
[1.0.0]: https://github.com/gonogo/jira-mcp-toolkit/releases/tag/v1.0.0
