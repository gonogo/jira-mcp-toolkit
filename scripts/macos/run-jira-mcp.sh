#!/usr/bin/env bash
# Resolve jira-mcp-token from macOS Keychain and launch pinned mcp-atlassian.
# Intended as the MCP stdio command — no token is written to disk.
set -euo pipefail

IMAGE="${MCP_ATLASSIAN_IMAGE:-ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b}"
ACCOUNT="${JIRA_KEYCHAIN_ACCOUNT:-$USER}"
SERVICE="${JIRA_KEYCHAIN_SERVICE:-jira-mcp-token}"

if [[ -z "${JIRA_URL:-}" || -z "${JIRA_USERNAME:-}" || -z "${ENABLED_TOOLS:-}" ]]; then
  echo "hardened-jira-mcp: JIRA_URL, JIRA_USERNAME, and ENABLED_TOOLS must be set in the MCP env block." >&2
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "hardened-jira-mcp: docker not found on PATH." >&2
  exit 1
fi

token="$(security find-generic-password -a "$ACCOUNT" -s "$SERVICE" -w 2>/dev/null || true)"
# Trim whitespace/newlines — a trailing newline in Keychain breaks Basic auth.
token="${token#"${token%%[![:space:]]*}"}"
token="${token%"${token##*[![:space:]]}"}"
if [[ -z "$token" ]]; then
  echo "hardened-jira-mcp: no Keychain item '${SERVICE}' for account '${ACCOUNT}'." >&2
  echo "Run scripts/macos/setup.sh (or scripts/macos/store-token.sh) first." >&2
  exit 1
fi

export JIRA_API_TOKEN="$token"
unset token

exec docker run --rm -i \
  --read-only \
  --tmpfs /tmp \
  --cap-drop=ALL \
  --security-opt=no-new-privileges \
  -e JIRA_URL \
  -e JIRA_USERNAME \
  -e JIRA_API_TOKEN \
  -e ENABLED_TOOLS \
  -e JIRA_PROJECTS_FILTER \
  "$IMAGE"
