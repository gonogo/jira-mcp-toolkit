#!/usr/bin/env bash
# Store (or update) the Jira API token in the macOS login keychain.
set -euo pipefail

ACCOUNT="${JIRA_KEYCHAIN_ACCOUNT:-$USER}"
SERVICE="${JIRA_KEYCHAIN_SERVICE:-jira-mcp-token}"

echo "Storing scoped Jira API token in Keychain as service '${SERVICE}' (account: ${ACCOUNT})."
echo "Paste the token from id.atlassian.com (Create API token with scopes)."
echo "It will not be echoed."

# Read via bash (not `security -w` prompt) so we can trim whitespace/newlines
# before storing — a trailing newline makes every API call 401.
token=""
while [[ -z "$token" ]]; do
  read -r -s -p "Scoped API token: " token
  echo
  # Trim leading/trailing whitespace including CR/LF from paste.
  token="${token#"${token%%[![:space:]]*}"}"
  token="${token%"${token##*[![:space:]]}"}"
  if [[ -z "$token" ]]; then
    echo "Token was empty — paste again." >&2
  fi
done

security add-generic-password -a "$ACCOUNT" -s "$SERVICE" -U -w "$token"
unset token

echo "Stored (${SERVICE}). On first MCP launch, allow Keychain access when macOS prompts."
