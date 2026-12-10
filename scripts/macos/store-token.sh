#!/usr/bin/env bash
# Store (or update) the Jira API token in the macOS login keychain.
set -euo pipefail

ACCOUNT="${JIRA_KEYCHAIN_ACCOUNT:-$USER}"
SERVICE="${JIRA_KEYCHAIN_SERVICE:-jira-mcp-token}"

echo "Storing Jira API token in Keychain as service '${SERVICE}' (account: ${ACCOUNT})."
echo "Paste the token when prompted. It will not be echoed."
security add-generic-password -a "$ACCOUNT" -s "$SERVICE" -w -U

echo "Stored. On first MCP launch, allow Keychain access when macOS prompts."
