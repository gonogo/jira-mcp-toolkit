#!/usr/bin/env bash
# Store (or update) the Jira API token in Docker MCP Toolkit secrets.
# Never writes the token to config files or the repo.
set -euo pipefail

SECRET_NAME="${JIRA_MCP_SECRET_NAME:-jira-mcp-atlassian.api_token}"

if ! command -v docker >/dev/null 2>&1; then
  echo "docker not found. Install Docker Desktop and enable MCP Toolkit." >&2
  exit 1
fi
if ! docker mcp version >/dev/null 2>&1; then
  echo "docker mcp unavailable. Enable MCP Toolkit in Docker Desktop, then re-run." >&2
  exit 1
fi

echo "Storing scoped Jira API token as Docker MCP secret '${SECRET_NAME}'."
echo "Paste the token from id.atlassian.com (Create API token with scopes)."
echo "It will not be echoed."

token=""
while [[ -z "$token" ]]; do
  read -r -s -p "Scoped API token: " token
  echo
  token="${token#"${token%%[![:space:]]*}"}"
  token="${token%"${token##*[![:space:]]}"}"
  if [[ -z "$token" ]]; then
    echo "Token was empty — paste again." >&2
  fi
done

# docker mcp secret set fails if the secret already exists (macOS: Keychain -25299).
if docker mcp secret ls 2>/dev/null | grep -Fq "$SECRET_NAME"; then
  docker mcp secret rm "$SECRET_NAME" >/dev/null
fi
printf '%s' "$token" | docker mcp secret set "$SECRET_NAME"
unset token

echo "Stored (${SECRET_NAME}). Injected only into the MCP gateway → container boundary."
