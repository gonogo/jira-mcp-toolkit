# Changelog

All notable changes to this toolkit are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

[Unreleased]: https://github.com/gonogo/jira-mcp-toolkit/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/gonogo/jira-mcp-toolkit/releases/tag/v1.0.0
