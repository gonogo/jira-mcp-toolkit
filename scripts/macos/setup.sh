#!/usr/bin/env bash
# Interactive setup for hardened-jira-mcp on macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${MCP_ATLASSIAN_IMAGE:-ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b}"
DEFAULT_URL="https://eaflood.atlassian.net"
DEFAULT_FILTER="SUB"
READONLY_TOOLS="jira_search,jira_get_issue"
WRITE_TOOLS="jira_search,jira_get_issue,jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue"

echo "=== hardened-jira-mcp setup (macOS) ==="
echo "Repo: $ROOT"
echo

# --- Docker ---
if ! command -v docker >/dev/null 2>&1; then
  echo "Docker is required. Install Docker Desktop, then re-run this script." >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "Docker is installed but not running. Start Docker Desktop, then re-run." >&2
  exit 1
fi
echo "Pulling pinned image: $IMAGE"
docker pull "$IMAGE"
echo

# --- Identity ---
echo "Press Enter to keep a value shown in [brackets]."
echo
echo "Jira site URL — the address in your browser when using Jira"
echo "(e.g. https://yourcompany.atlassian.net)."
echo "Press Enter to use the default below."
read -r -p "Jira site URL [$DEFAULT_URL]: " JIRA_URL
JIRA_URL="${JIRA_URL:-$DEFAULT_URL}"
echo
echo "Jira email — the Atlassian account that owns the API token."
echo "Required; there is no default."
read -r -p "Jira email (API token owner): " JIRA_USERNAME
if [[ -z "$JIRA_USERNAME" ]]; then
  echo "Email is required." >&2
  exit 1
fi
echo
echo "Projects filter — comma-separated Jira project keys the assistant may"
echo "access (the ticket prefix, e.g. SUB in SUB-123). Press Enter to use the default."
read -r -p "Jira projects filter [$DEFAULT_FILTER]: " JIRA_PROJECTS_FILTER
JIRA_PROJECTS_FILTER="${JIRA_PROJECTS_FILTER:-$DEFAULT_FILTER}"
echo

# --- Token ---
if security find-generic-password -a "$USER" -s "jira-mcp-token" -w >/dev/null 2>&1; then
  echo "A Jira API token is already stored in Keychain as jira-mcp-token."
  echo "Press Enter to keep it (default: No = keep). Type y to replace it."
  read -r -p "Keychain already has jira-mcp-token. Replace it? [y/N]: " REPLACE
  if [[ "${REPLACE:-}" =~ ^[Yy]$ ]]; then
    bash "$ROOT/scripts/macos/store-token.sh"
  else
    echo "Keeping existing Keychain token."
  fi
else
  echo "Next you'll paste your Jira API token. It is stored only in Keychain"
  echo "(not in config files). The characters are hidden as you type."
  bash "$ROOT/scripts/macos/store-token.sh"
fi
echo

# --- Profile ---
echo "Tool profile — which Jira actions the assistant may use."
echo "Press Enter for 1 (readonly; recommended to start)."
echo "  1) jira-readonly (default) — search + get issue only"
echo "  2) jira — adds create/update/comment/transition"
echo "  3) both"
read -r -p "Choice [1]: " PROFILE_CHOICE
PROFILE_CHOICE="${PROFILE_CHOICE:-1}"
INSTALL_READONLY=0
INSTALL_WRITE=0
case "$PROFILE_CHOICE" in
  1) INSTALL_READONLY=1 ;;
  2) INSTALL_WRITE=1 ;;
  3) INSTALL_READONLY=1; INSTALL_WRITE=1 ;;
  *) echo "Invalid choice." >&2; exit 1 ;;
esac
echo

# --- Agents ---
echo "Agents — which AI apps should get this MCP config."
echo "Enter a comma-separated list, or press Enter for cursor only."
echo "  cursor, claude, vscode"
read -r -p "Agents [cursor]: " AGENTS_RAW
AGENTS_RAW="$(echo "${AGENTS_RAW:-cursor}" | tr '[:upper:]' '[:lower:]')"
INSTALL_CURSOR=0
INSTALL_CLAUDE=0
INSTALL_VSCODE=0
IFS=',' read -r -a AGENT_LIST <<< "$AGENTS_RAW"
for a in "${AGENT_LIST[@]}"; do
  a="$(echo "$a" | xargs)"
  case "$a" in
    cursor) INSTALL_CURSOR=1 ;;
    claude|claude-code|claude_code) INSTALL_CLAUDE=1 ;;
    vscode|vs-code|code) INSTALL_VSCODE=1 ;;
    *) echo "Unknown agent: $a" >&2; exit 1 ;;
  esac
done
if (( INSTALL_CURSOR + INSTALL_CLAUDE + INSTALL_VSCODE == 0 )); then
  echo "Select at least one agent." >&2
  exit 1
fi
echo

build_entries() {
  local out="$1"
  python3 - "$out" <<'PY' || return 1
import json, os, sys
out = sys.argv[1]
root = os.environ["ROOT"]
email = os.environ["JIRA_USERNAME"]
url = os.environ["JIRA_URL"]
filt = os.environ["JIRA_PROJECTS_FILTER"]
image = os.environ["IMAGE"]
entries = {}
cmd = f"{root}/scripts/macos/run-jira-mcp.sh"

def env_for(tools):
    return {
        "JIRA_URL": url,
        "JIRA_USERNAME": email,
        "JIRA_PROJECTS_FILTER": filt,
        "ENABLED_TOOLS": tools,
        "MCP_ATLASSIAN_IMAGE": image,
    }

if os.environ.get("INSTALL_READONLY") == "1":
    entries["jira-readonly"] = {"command": cmd, "args": [], "env": env_for(os.environ["READONLY_TOOLS"])}
if os.environ.get("INSTALL_WRITE") == "1":
    entries["jira"] = {"command": cmd, "args": [], "env": env_for(os.environ["WRITE_TOOLS"])}
with open(out, "w", encoding="utf-8") as f:
    json.dump(entries, f, indent=2)
    f.write("\n")
PY
}

export ROOT JIRA_URL JIRA_USERNAME JIRA_PROJECTS_FILTER IMAGE
export INSTALL_READONLY INSTALL_WRITE READONLY_TOOLS WRITE_TOOLS

TMP_ENTRIES="$(mktemp)"
trap 'rm -f "$TMP_ENTRIES"' EXIT
build_entries "$TMP_ENTRIES"

MERGE="$ROOT/scripts/merge-mcp.py"

if (( INSTALL_CURSOR )); then
  echo "--- Cursor (~/.cursor/mcp.json) ---"
  mkdir -p "$HOME/.cursor"
  python3 "$MERGE" --config "$HOME/.cursor/mcp.json" --servers-key mcpServers --entries "$TMP_ENTRIES"
fi

if (( INSTALL_CLAUDE )); then
  echo "--- Claude Code (~/.claude.json user mcpServers) ---"
  python3 "$MERGE" --config "$HOME/.claude.json" --servers-key mcpServers --entries "$TMP_ENTRIES"
fi

if (( INSTALL_VSCODE )); then
  VSCODE_MCP="$HOME/Library/Application Support/Code/User/mcp.json"
  echo "--- VS Code ($VSCODE_MCP) ---"
  mkdir -p "$(dirname "$VSCODE_MCP")"
  python3 "$MERGE" --config "$VSCODE_MCP" --servers-key servers --entries "$TMP_ENTRIES" --vscode-stdio
fi
echo

# --- Kontext (recommended, optional) ---
echo "Kontext (optional, recommended) — extra guardrails around agent tool use."
echo "Press Enter to install/configure it (default: Yes). Type n to skip."
read -r -p "Install/configure Kontext CLI? (recommended) [Y/n]: " KONTEXT
KONTEXT="${KONTEXT:-Y}"
if [[ "$KONTEXT" =~ ^[Yy]$ ]]; then
  if command -v brew >/dev/null 2>&1; then
    if ! command -v kontext >/dev/null 2>&1; then
      echo "Installing Kontext via Homebrew cask..."
      brew install --cask kontext-security/tap/kontext || {
        echo "Kontext install failed. You can retry later: brew install --cask kontext-security/tap/kontext" >&2
      }
    fi
    if command -v kontext >/dev/null 2>&1; then
      echo "Run: kontext setup   (paste your Kontext API key when asked)"
      echo "Then: kontext doctor"
      echo "Start in Observe mode; switch to Enforce after a few days of baseline."
      echo "Press Enter to skip running setup now (default: No). Type y to run it."
      read -r -p "Run 'kontext setup' now? [y/N]: " RUN_SETUP
      if [[ "${RUN_SETUP:-}" =~ ^[Yy]$ ]]; then
        kontext setup || true
      fi
      if command -v kontext >/dev/null 2>&1; then
        kontext doctor || true
      fi
    fi
  else
    echo "Homebrew not found. Install Kontext from https://docs.kontext.security/getting-started/quickstart when ready."
  fi
else
  echo "Skipping Kontext. You can add it later — see docs/guide.md."
fi

echo
echo "=== Setup complete ==="
echo "Restart selected agents so they reload MCP config."
echo "Default profile is readonly. Writes use the 'jira' server when installed."
echo "Verify: no token in mcp.json; agent lists only enabled Jira tools."
echo "Guide: $ROOT/docs/guide.md"
