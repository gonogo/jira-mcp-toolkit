#!/usr/bin/env bash
# Interactive setup for hardened-jira-mcp on macOS.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
IMAGE="${MCP_ATLASSIAN_IMAGE:-ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b}"
DEFAULT_SITE_URL="https://eaflood.atlassian.net"
DEFAULT_FILTER="SUB"
READONLY_TOOLS="jira_search,jira_get_issue"
WRITE_TOOLS="jira_search,jira_get_issue,jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue"
# Classic scopes for Create API token with scopes (id.atlassian.com).
# /myself (setup verify + MCP startup) needs read:jira-user; search/get need read:jira-work.
READONLY_SCOPES="read:jira-work, read:jira-user"
WRITE_SCOPES="read:jira-work, write:jira-work, read:jira-user"
TOTAL_STEPS=7

# --- TUI helpers (zero deps) ---
USE_COLOR=0
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
  USE_COLOR=1
fi

if (( USE_COLOR )); then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_DIM=$'\033[2m'
  C_CYAN=$'\033[36m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_RED=$'\033[31m'
  C_BLUE=$'\033[34m'
else
  C_RESET= C_BOLD= C_DIM= C_CYAN= C_GREEN= C_YELLOW= C_RED= C_BLUE=
fi

MARK_OK="✓"
MARK_INFO="→"
MARK_WARN="!"
MARK_ERR="✗"

banner() {
  echo
  echo "${C_BOLD}${C_CYAN}┌──────────────────────────────────────────────┐${C_RESET}"
  echo "${C_BOLD}${C_CYAN}│  hardened-jira-mcp setup  (macOS)            │${C_RESET}"
  echo "${C_BOLD}${C_CYAN}└──────────────────────────────────────────────┘${C_RESET}"
  echo "${C_DIM}Repo: $ROOT${C_RESET}"
  echo
  echo "${C_DIM}Press Enter to keep values shown in [brackets].${C_RESET}"
  echo
}

step() {
  local n="$1" title="$2"
  echo
  echo "${C_BOLD}${C_BLUE}[$n/$TOTAL_STEPS] $title${C_RESET}"
  echo "${C_DIM}$(printf '%.0s-' {1..44})${C_RESET}"
}

ok()   { echo "${C_GREEN}${MARK_OK}${C_RESET} $*"; }
info() { echo "${C_CYAN}${MARK_INFO}${C_RESET} $*"; }
warn() { echo "${C_YELLOW}${MARK_WARN}${C_RESET} $*" >&2; }
err()  { echo "${C_RED}${MARK_ERR}${C_RESET} $*" >&2; }

ask() {
  # ask "Prompt" [default] -> sets REPLY
  local prompt="$1" default="${2-}"
  local hint=""
  if [[ -n "$default" ]]; then
    hint=" [$default]"
  fi
  read -r -p "${prompt}${hint}: " REPLY
  if [[ -z "$REPLY" && -n "$default" ]]; then
    REPLY="$default"
  fi
}

confirm() {
  # confirm "Prompt" Y|N -> returns 0 for yes
  local prompt="$1" default="${2:-N}" reply
  local hint
  if [[ "$default" =~ ^[Yy]$ ]]; then
    hint="[Y/n]"
  else
    hint="[y/N]"
  fi
  read -r -p "${prompt} ${hint}: " reply
  reply="${reply:-$default}"
  [[ "$reply" =~ ^[Yy]$ ]]
}

menu_one() {
  # menu_one "Prompt" default_index "label1" "label2" ...
  # prints options, re-prompts until valid; sets MENU_CHOICE (1-based)
  local prompt="$1" default="$2"
  shift 2
  local -a labels=("$@")
  local n="${#labels[@]}" i choice
  while true; do
    echo "$prompt"
    for (( i=0; i<n; i++ )); do
      echo "  $((i+1))) ${labels[$i]}"
    done
    ask "Choice" "$default"
    choice="$REPLY"
    if [[ "$choice" =~ ^[0-9]+$ ]] && (( choice >= 1 && choice <= n )); then
      MENU_CHOICE="$choice"
      return 0
    fi
    warn "Pick a number between 1 and $n."
  done
}

menu_multi() {
  # menu_multi "Prompt" "default_csv_indexes" "label1" "label2" ...
  # Toggle with numbers (e.g. 2 or 1,3). Enter confirms when ≥1 selected.
  # Sets MENU_SELECTED as space-separated 1-based indexes.
  local prompt="$1" defaults="$2"
  shift 2
  local -a labels=("$@")
  local n="${#labels[@]}"
  local -a selected=()
  local i d tok input

  for (( i=0; i<n; i++ )); do
    selected[$i]=0
  done
  IFS=',' read -r -a _defs <<< "$defaults"
  for d in "${_defs[@]}"; do
    d="${d//[[:space:]]/}"
    if [[ "$d" =~ ^[0-9]+$ ]] && (( d >= 1 && d <= n )); then
      selected[$((d-1))]=1
    fi
  done

  echo "$prompt"
  echo "${C_DIM}Toggle with numbers (e.g. 2 or 1,3). Enter when done.${C_RESET}"
  while true; do
    for (( i=0; i<n; i++ )); do
      if (( selected[i] )); then
        echo "  ${C_GREEN}[x]${C_RESET} $((i+1))) ${labels[$i]}"
      else
        echo "  [ ] $((i+1))) ${labels[$i]}"
      fi
    done
    read -r -p "Toggle / Enter to confirm: " input
    if [[ -z "$input" ]]; then
      local count=0
      MENU_SELECTED=()
      for (( i=0; i<n; i++ )); do
        if (( selected[i] )); then
          MENU_SELECTED+=("$((i+1))")
          (( count++ )) || true
        fi
      done
      if (( count == 0 )); then
        warn "Select at least one option."
        continue
      fi
      return 0
    fi
    input="${input// /}"
    IFS=',' read -r -a toks <<< "$input"
    local any=0
    for tok in "${toks[@]}"; do
      if [[ "$tok" =~ ^[0-9]+$ ]] && (( tok >= 1 && tok <= n )); then
        if (( selected[tok-1] )); then
          selected[$((tok-1))]=0
        else
          selected[$((tok-1))]=1
        fi
        any=1
      else
        warn "Ignoring invalid choice: $tok"
      fi
    done
    if (( ! any )); then
      warn "Enter numbers 1–$n to toggle, or press Enter to confirm."
    fi
    echo
  done
}

resolve_cloud_id() {
  # resolve_cloud_id "https://site.atlassian.net" -> sets CLOUD_ID
  local site="$1"
  local tenant_url="${site%/}/_edge/tenant_info"
  local body cloud_id
  info "Looking up Cloud ID from ${tenant_url}…"
  if ! body="$(curl --silent --show-error --fail --max-time 20 "$tenant_url" 2>/dev/null)"; then
    err "Could not reach ${tenant_url}."
    err "Check the site URL, or paste the Cloud ID from that page in a browser."
    return 1
  fi
  cloud_id="$(
    printf '%s' "$body" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(1)
cid = data.get("cloudId") or data.get("cloud_id") or ""
if not cid:
    sys.exit(1)
print(cid)
' 2>/dev/null
  )" || true
  if [[ -z "$cloud_id" ]]; then
    err "Could not parse cloudId from tenant_info response."
    return 1
  fi
  CLOUD_ID="$cloud_id"
  return 0
}

remind_scoped_token() {
  echo
  warn "Scoped token auth failed against the gateway."
  echo "Confirm all of:"
  echo "  • Token from ${C_BOLD}Create API token with scopes${C_RESET} (not an unscoped token)"
  echo "  • App ${C_BOLD}Jira${C_RESET}; classic scopes for this profile:"
  if (( INSTALL_WRITE )); then
    echo "      ${C_BOLD}${WRITE_SCOPES}${C_RESET}"
  else
    echo "      ${C_BOLD}${READONLY_SCOPES}${C_RESET}"
  fi
  echo "  • Email matches the Atlassian account that owns the token"
  echo "  • API URL is the gateway (setup set: $JIRA_URL)"
  echo "Details: $ROOT/docs/guide.md#scoped-api-tokens"
  echo
}

# verify_jira_auth -> 0 on success; prints account display name via ok()
# Sets VERIFY_HTTP to the status code (or 000 on transport failure).
verify_jira_auth() {
  local token http body display detail
  VERIFY_HTTP="000"
  if ! token="$(security find-generic-password -a "$USER" -s "jira-mcp-token" -w 2>/dev/null)"; then
    err "No Keychain item jira-mcp-token."
    return 1
  fi
  # Trim whitespace/newlines — a trailing newline in Keychain is a common paste footgun.
  token="${token#"${token%%[![:space:]]*}"}"
  token="${token%"${token##*[![:space:]]}"}"
  if [[ -z "$token" ]]; then
    err "Keychain item jira-mcp-token is empty."
    return 1
  fi

  info "Checking credentials against ${JIRA_URL}/rest/api/3/myself…"
  info "Using Keychain token (len ${#token}) with email ${JIRA_USERNAME}"
  body="$(mktemp)"
  http="$(
    curl --silent --show-error --max-time 20 \
      -o "$body" -w "%{http_code}" \
      -u "${JIRA_USERNAME}:${token}" \
      -H "Accept: application/json" \
      "${JIRA_URL}/rest/api/3/myself" 2>/dev/null
  )" || http="000"
  unset token
  VERIFY_HTTP="$http"

  if [[ "$http" == "200" ]]; then
    display="$(
      python3 -c '
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(1)
name = d.get("displayName") or d.get("emailAddress") or d.get("accountId") or "authenticated"
print(name)
' "$body" 2>/dev/null
    )" || display="authenticated"
    rm -f "$body"
    ok "Authenticated as ${display}"
    return 0
  fi

  detail="$(
    python3 -c '
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding="utf-8"))
except Exception:
    sys.exit(0)
msg = d.get("message") or ""
errs = d.get("errorMessages") or []
if isinstance(errs, list) and errs:
    msg = (msg + " — " if msg else "") + "; ".join(str(x) for x in errs)
if msg:
    print(msg)
' "$body" 2>/dev/null
  )" || detail=""

  if [[ "$http" == "401" || "$http" == "403" ]]; then
    err "Jira returned HTTP ${http} (authentication/authorization failed)."
    if [[ -n "$detail" ]]; then
      err "Jira said: ${detail}"
    fi
    if [[ "$detail" == *"scope does not match"* ]]; then
      err "Token authenticated but is missing a required scope — include ${READONLY_SCOPES}."
    fi
  elif [[ "$http" == "000" ]]; then
    err "Could not reach ${JIRA_URL} (network or TLS error)."
  else
    err "Jira returned HTTP ${http} for /myself."
    if [[ -n "$detail" ]]; then
      err "Jira said: ${detail}"
    fi
  fi
  rm -f "$body"
  return 1
}

summary_panel() {
  local api_url="$1" site_url="$2" email="$3" filter="$4" profiles="$5" agents="$6" kontext="$7"
  echo
  echo "${C_BOLD}${C_GREEN}┌──────────────────────────────────────────────┐${C_RESET}"
  echo "${C_BOLD}${C_GREEN}│  Setup complete                              │${C_RESET}"
  echo "${C_BOLD}${C_GREEN}└──────────────────────────────────────────────┘${C_RESET}"
  echo "  ${C_DIM}API URL${C_RESET}      $api_url"
  echo "  ${C_DIM}Site URL${C_RESET}     $site_url"
  echo "  ${C_DIM}Email${C_RESET}        $email"
  echo "  ${C_DIM}Projects${C_RESET}     $filter"
  echo "  ${C_DIM}Profile(s)${C_RESET}   $profiles"
  echo "  ${C_DIM}Agents${C_RESET}       $agents"
  echo "  ${C_DIM}Kontext${C_RESET}      $kontext"
  echo
  info "Restart selected agents so they reload MCP config."
  info "Verify: no token in mcp.json; agent lists only enabled Jira tools."
  info "Guide: $ROOT/docs/guide.md"
  echo
}

# --- Banner ---
banner

# --- 1. Docker ---
step 1 "Docker"
if ! command -v docker >/dev/null 2>&1; then
  err "Docker is required. Install Docker Desktop, then re-run this script."
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  err "Docker is installed but not running. Start Docker Desktop, then re-run."
  exit 1
fi
ok "Docker is available"
info "Pulling pinned image…"
echo "${C_DIM}$IMAGE${C_RESET}"
docker pull "$IMAGE"
ok "Image ready"

# --- 2. Identity ---
step 2 "Jira identity"
echo "Jira site URL — the address in your browser when using Jira"
echo "(e.g. https://yourcompany.atlassian.net)."
echo "Scoped API tokens need the Atlassian gateway URL, so setup looks up"
echo "your Cloud ID from this site and stores that gateway URL in config."
ask "Jira site URL" "$DEFAULT_SITE_URL"
JIRA_SITE_URL="${REPLY%/}"
CLOUD_ID=""
if ! resolve_cloud_id "$JIRA_SITE_URL"; then
  echo
  warn "Automatic Cloud ID lookup failed."
  echo "Open ${JIRA_SITE_URL}/_edge/tenant_info in a browser and paste the"
  echo "cloudId value (a UUID)."
  while true; do
    ask "Cloud ID"
    CLOUD_ID="${REPLY//[[:space:]]/}"
    if [[ -n "$CLOUD_ID" ]]; then
      break
    fi
    warn "Cloud ID is required for scoped tokens."
  done
fi
JIRA_URL="https://api.atlassian.com/ex/jira/${CLOUD_ID}"
ok "Cloud ID: $CLOUD_ID"
ok "API URL:  $JIRA_URL"
echo
echo "Jira email — the Atlassian account that owns the API token."
echo "Required; there is no default."
while true; do
  ask "Jira email (API token owner)"
  JIRA_USERNAME="$REPLY"
  if [[ -n "$JIRA_USERNAME" ]]; then
    break
  fi
  warn "Email is required."
done
echo
echo "Projects filter — comma-separated Jira project keys the assistant may"
echo "access (the ticket prefix, e.g. SUB in SUB-123)."
ask "Jira projects filter" "$DEFAULT_FILTER"
JIRA_PROJECTS_FILTER="$REPLY"
ok "Identity set"

# --- 3. Profile ---
step 3 "Tool profile"
menu_one "Which Jira actions may the assistant use? (Enter keeps readonly)" 1 \
  "jira-readonly — search + get issue only (recommended)" \
  "jira — adds create / update / comment / transition" \
  "both"
INSTALL_READONLY=0
INSTALL_WRITE=0
case "$MENU_CHOICE" in
  1) INSTALL_READONLY=1 ;;
  2) INSTALL_WRITE=1 ;;
  3) INSTALL_READONLY=1; INSTALL_WRITE=1 ;;
esac
PROFILE_SUMMARY=()
(( INSTALL_READONLY )) && PROFILE_SUMMARY+=("jira-readonly")
(( INSTALL_WRITE )) && PROFILE_SUMMARY+=("jira")
ok "Profile: ${PROFILE_SUMMARY[*]}"

# --- 4. Token ---
step 4 "Scoped API token (Keychain)"
echo "Create an API token with scopes at:"
echo "  ${C_BOLD}https://id.atlassian.com/manage-profile/security/api-tokens${C_RESET}"
echo "Choose ${C_BOLD}Create API token with scopes${C_RESET}, app ${C_BOLD}Jira${C_RESET}, then:"
if (( INSTALL_WRITE )); then
  echo "  Classic scopes: ${C_BOLD}${WRITE_SCOPES}${C_RESET}"
  echo "  (covers search/read plus create, update, comment, transition)"
else
  echo "  Classic scopes: ${C_BOLD}${READONLY_SCOPES}${C_RESET}"
  echo "  (read:jira-user is required for auth checks; add write:jira-work later for writes)"
fi
echo "Prefer a short expiry. Do not grant delete or admin scopes."
echo "Details: $ROOT/docs/guide.md#scoped-api-tokens"
echo
echo "Important: setup verifies the token ${C_BOLD}stored in Keychain${C_RESET}, not a token"
echo "you only pasted into a one-off curl. If curl worked but Keychain is stale, replace it."
echo
if security find-generic-password -a "$USER" -s "jira-mcp-token" -w >/dev/null 2>&1; then
  info "A Jira API token is already stored in Keychain as jira-mcp-token."
  if confirm "Replace the existing Keychain token?" Y; then
    bash "$ROOT/scripts/macos/store-token.sh"
    ok "Token updated in Keychain"
  else
    ok "Keeping existing Keychain token"
  fi
else
  info "Next you'll paste your scoped Jira API token. It is stored only in"
  info "Keychain (not in config files). The characters are hidden as you type."
  bash "$ROOT/scripts/macos/store-token.sh"
  ok "Token stored in Keychain"
fi

echo
while true; do
  if verify_jira_auth; then
    break
  fi
  if [[ "${VERIFY_HTTP:-}" == "401" || "${VERIFY_HTTP:-}" == "403" ]]; then
    remind_scoped_token
    warn "A successful one-off curl does not update Keychain — paste the working token now."
    if ! confirm "Store a new scoped token in Keychain and retry?" Y; then
      err "Setup stopped: Jira credentials were not verified."
      exit 1
    fi
    bash "$ROOT/scripts/macos/store-token.sh"
    ok "Token updated in Keychain"
    continue
  fi
  # Network / unexpected HTTP
  if ! confirm "Retry the credential check?" Y; then
    err "Setup stopped: could not verify Jira credentials."
    exit 1
  fi
done

# --- 5. Agents ---
step 5 "Agents"
menu_multi "Which AI apps should get this MCP config? (default: cursor)" "1" \
  "cursor" \
  "claude (Claude Code)" \
  "vscode"
INSTALL_CURSOR=0
INSTALL_CLAUDE=0
INSTALL_VSCODE=0
AGENT_SUMMARY=()
for idx in "${MENU_SELECTED[@]}"; do
  case "$idx" in
    1) INSTALL_CURSOR=1; AGENT_SUMMARY+=("cursor") ;;
    2) INSTALL_CLAUDE=1; AGENT_SUMMARY+=("claude") ;;
    3) INSTALL_VSCODE=1; AGENT_SUMMARY+=("vscode") ;;
  esac
done
ok "Agents: ${AGENT_SUMMARY[*]}"

# --- 6. Merge configs ---
step 6 "Write agent configs"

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

# If only one profile is being installed, refresh shared env on an existing sibling
# (jira <-> jira-readonly) so gateway URL / email / filter / image cannot drift.
sync_sibling_env() {
  local config="$1" servers_key="$2" entries_file="$3"
  python3 - "$config" "$servers_key" "$entries_file" <<'PY' || return 1
import json, os, sys
from pathlib import Path

config_path = Path(sys.argv[1])
servers_key = sys.argv[2]
entries_path = Path(sys.argv[3])
pair = ("jira-readonly", "jira")

entries = json.loads(entries_path.read_text(encoding="utf-8"))
if not config_path.exists():
    sys.exit(0)
try:
    config = json.loads(config_path.read_text(encoding="utf-8") or "{}")
except Exception:
    sys.exit(0)
servers = config.get(servers_key) or {}
if not isinstance(servers, dict):
    sys.exit(0)

url = os.environ["JIRA_URL"]
email = os.environ["JIRA_USERNAME"]
filt = os.environ["JIRA_PROJECTS_FILTER"]
image = os.environ["IMAGE"]
shared = {
    "JIRA_URL": url,
    "JIRA_USERNAME": email,
    "JIRA_PROJECTS_FILTER": filt,
    "MCP_ATLASSIAN_IMAGE": image,
}

synced = []
for name in pair:
    if name in entries:
        continue
    sibling = servers.get(name)
    if not isinstance(sibling, dict):
        continue
    env = sibling.get("env")
    if not isinstance(env, dict):
        env = {}
        sibling["env"] = env
    for k, v in shared.items():
        env[k] = v
    entries[name] = sibling
    synced.append(name)

entries_path.write_text(json.dumps(entries, indent=2) + "\n", encoding="utf-8")
if synced:
    print(",".join(synced))
PY
}

merge_agent_config() {
  local label="$1" config="$2" servers_key="$3"
  shift 3
  local extra_args=("$@")
  local entries_for_merge
  entries_for_merge="$(mktemp)"
  cp "$TMP_ENTRIES" "$entries_for_merge"
  local synced
  synced="$(sync_sibling_env "$config" "$servers_key" "$entries_for_merge" || true)"
  if [[ -n "${synced:-}" ]]; then
    info "Also syncing shared Jira env on existing: ${synced//,/, }"
  fi
  # ${arr[@]+"${arr[@]}"} avoids "unbound variable" under set -u when the array is empty
  # (Cursor/Claude have no extra merge flags; VS Code passes --vscode-stdio).
  python3 "$MERGE" --config "$config" --servers-key "$servers_key" --entries "$entries_for_merge" \
    ${extra_args[@]+"${extra_args[@]}"}
  rm -f "$entries_for_merge"
  ok "$label config updated"
}

export ROOT JIRA_URL JIRA_USERNAME JIRA_PROJECTS_FILTER IMAGE
export INSTALL_READONLY INSTALL_WRITE READONLY_TOOLS WRITE_TOOLS

TMP_ENTRIES="$(mktemp)"
trap 'rm -f "$TMP_ENTRIES"' EXIT
build_entries "$TMP_ENTRIES"

MERGE="$ROOT/scripts/merge-mcp.py"

if (( INSTALL_CURSOR )); then
  info "Cursor (~/.cursor/mcp.json)"
  mkdir -p "$HOME/.cursor"
  merge_agent_config "Cursor" "$HOME/.cursor/mcp.json" mcpServers
fi

if (( INSTALL_CLAUDE )); then
  info "Claude Code (~/.claude.json)"
  merge_agent_config "Claude Code" "$HOME/.claude.json" mcpServers
fi

if (( INSTALL_VSCODE )); then
  VSCODE_MCP="$HOME/Library/Application Support/Code/User/mcp.json"
  info "VS Code ($VSCODE_MCP)"
  mkdir -p "$(dirname "$VSCODE_MCP")"
  merge_agent_config "VS Code" "$VSCODE_MCP" servers --vscode-stdio
fi

# --- 7. Kontext ---
step 7 "Kontext (optional, recommended)"
echo "Extra guardrails around agent tool use."
KONTEXT_SUMMARY="skipped"
if confirm "Install/configure Kontext CLI?" Y; then
  KONTEXT_SUMMARY="offered"
  if command -v brew >/dev/null 2>&1; then
    if ! command -v kontext >/dev/null 2>&1; then
      info "Installing Kontext via Homebrew cask…"
      brew install --cask kontext-security/tap/kontext || {
        warn "Kontext install failed. Retry later: brew install --cask kontext-security/tap/kontext"
      }
    fi
    if command -v kontext >/dev/null 2>&1; then
      ok "kontext is on PATH"
      info "Run: kontext setup   (paste your Kontext API key when asked)"
      info "Then: kontext doctor"
      info "Start in Observe mode; switch to Enforce after a few days of baseline."
      if confirm "Run 'kontext setup' now?" N; then
        kontext setup || true
      fi
      if command -v kontext >/dev/null 2>&1; then
        kontext doctor || true
      fi
      KONTEXT_SUMMARY="configured"
    fi
  else
    warn "Homebrew not found. Install Kontext from https://docs.kontext.security/getting-started/quickstart when ready."
    KONTEXT_SUMMARY="manual (no Homebrew)"
  fi
else
  info "Skipping Kontext. You can add it later — see docs/guide.md."
fi

summary_panel \
  "$JIRA_URL" \
  "$JIRA_SITE_URL" \
  "$JIRA_USERNAME" \
  "$JIRA_PROJECTS_FILTER" \
  "${PROFILE_SUMMARY[*]}" \
  "${AGENT_SUMMARY[*]}" \
  "$KONTEXT_SUMMARY"
