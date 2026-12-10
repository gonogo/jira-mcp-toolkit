#!/usr/bin/env bash
# Store (or update) the Jira API token in the macOS login keychain.
set -euo pipefail

ACCOUNT="${JIRA_KEYCHAIN_ACCOUNT:-$USER}"
SERVICE="${JIRA_KEYCHAIN_SERVICE:-jira-mcp-token}"

echo "Storing scoped Jira API token in Keychain as service '${SERVICE}' (account: ${ACCOUNT})."
echo "Paste the token from id.atlassian.com (Create API token with scopes)."
echo "It will not be echoed."
# -w must be last so security prompts for the password; -U before it updates in place.
security add-generic-password -a "$ACCOUNT" -s "$SERVICE" -U -w

echo "Stored. On first MCP launch, allow Keychain access when macOS prompts."
