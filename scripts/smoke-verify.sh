#!/usr/bin/env bash
# Non-interactive smoke checks for a workstation after setup (macOS-oriented).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${MCP_ATLASSIAN_IMAGE:-ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b}"
FAIL=0

pass() { echo "PASS  $*"; }
fail() { echo "FAIL  $*"; FAIL=1; }
info() { echo "INFO  $*"; }

echo "=== hardened-jira-mcp smoke verify ==="
echo

# 1) No plaintext token patterns in managed configs
check_no_token() {
  local file="$1"
  if [[ ! -f "$file" ]]; then
    info "skip missing: $file"
    return
  fi
  if grep -Eiq 'JIRA_API_TOKEN|api[_-]?token["'\'']?\s*[:=]' "$file"; then
    # Allow ENABLED_TOOLS and empty env names; flag suspicious long secrets
    if grep -Eiq 'JIRA_API_TOKEN\s*[:=]' "$file" || grep -Ei '"JIRA_API_TOKEN"\s*:\s*"[^"]+"' "$file"; then
      fail "possible plaintext token in $file"
      return
    fi
  fi
  # Heuristic: Atlassian API tokens are often long base64-ish; look for env value assignment of long secrets under jira keys
  if python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception as e:
    print(f"unreadable json: {e}")
    sys.exit(2)
servers = data.get("mcpServers") or data.get("servers") or {}
for name, entry in servers.items():
    if name not in ("jira", "jira-readonly"):
        continue
    env = (entry or {}).get("env") or {}
    for k, v in env.items():
        if k.upper() in ("JIRA_API_TOKEN", "ATLASSIAN_API_TOKEN") and str(v).strip():
            print(f"{name}.env.{k} is set in config")
            sys.exit(1)
        if "TOKEN" in k.upper() and isinstance(v, str) and len(v) > 20 and v not in (
            "jira_search,jira_get_issue",
        ):
            # ENABLED_TOOLS contains no TOKEN
            if "ENABLED" in k.upper():
                continue
            print(f"{name}.env.{k} looks like a secret in config")
            sys.exit(1)
sys.exit(0)
PY
  then
    pass "no plaintext Jira token in $file"
  else
    status=$?
    if [[ $status -eq 2 ]]; then
      info "could not parse $file"
    else
      fail "plaintext token risk in $file"
    fi
  fi
}

check_no_token "$HOME/.cursor/mcp.json"
check_no_token "$HOME/.claude.json"
check_no_token "$HOME/Library/Application Support/Code/User/mcp.json"

# 1b) Scoped tokens need the Atlassian gateway URL in JIRA_URL
check_gateway_url() {
  local file="$1" status=0 detail=""
  if [[ ! -f "$file" ]]; then
    return
  fi
  set +e
  detail="$(python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception:
    sys.exit(2)
servers = data.get("mcpServers") or data.get("servers") or {}
bad = []
checked = 0
for name, entry in servers.items():
    if name not in ("jira", "jira-readonly"):
        continue
    checked += 1
    url = str(((entry or {}).get("env") or {}).get("JIRA_URL") or "")
    if not url.startswith("https://api.atlassian.com/ex/jira/"):
        bad.append(f"{name}: {url or '(missing)'}")
if checked == 0:
    sys.exit(0)
if bad:
    print("; ".join(bad))
    sys.exit(1)
sys.exit(0)
PY
)"
  status=$?
  set -e
  if [[ $status -eq 0 ]]; then
    pass "JIRA_URL uses scoped-token gateway in $file (or no jira entries)"
  elif [[ $status -eq 2 ]]; then
    info "could not parse $file for JIRA_URL check"
  else
    fail "JIRA_URL must be https://api.atlassian.com/ex/jira/<cloudId> in $file (scoped tokens fail on *.atlassian.net)${detail:+ — $detail}"
  fi
}

check_gateway_url "$HOME/.cursor/mcp.json"
check_gateway_url "$HOME/.claude.json"
check_gateway_url "$HOME/Library/Application Support/Code/User/mcp.json"

# 1c) jira and jira-readonly must share the same JIRA_URL when both exist
check_matching_jira_urls() {
  local file="$1" status=0 detail=""
  if [[ ! -f "$file" ]]; then
    return
  fi
  set +e
  detail="$(python3 - "$file" <<'PY'
import json, sys
path = sys.argv[1]
try:
    data = json.load(open(path, encoding="utf-8"))
except Exception:
    sys.exit(2)
servers = data.get("mcpServers") or data.get("servers") or {}
urls = {}
for name in ("jira", "jira-readonly"):
    entry = servers.get(name)
    if not isinstance(entry, dict):
        continue
    urls[name] = str((entry.get("env") or {}).get("JIRA_URL") or "")
if len(urls) < 2:
    sys.exit(0)
vals = list(urls.values())
if vals[0] == vals[1]:
    sys.exit(0)
print(f"jira={urls.get('jira')!r} jira-readonly={urls.get('jira-readonly')!r}")
sys.exit(1)
PY
)"
  status=$?
  set -e
  if [[ $status -eq 0 ]]; then
    pass "jira / jira-readonly JIRA_URL match in $file (or only one present)"
  elif [[ $status -eq 2 ]]; then
    info "could not parse $file for matching JIRA_URL check"
  else
    fail "jira and jira-readonly JIRA_URL differ in $file (re-run setup to sync sibling env)${detail:+ — $detail}"
  fi
}

check_matching_jira_urls "$HOME/.cursor/mcp.json"
check_matching_jira_urls "$HOME/.claude.json"
check_matching_jira_urls "$HOME/Library/Application Support/Code/User/mcp.json"

# 2) Docker image present
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  if docker image inspect "$IMAGE" >/dev/null 2>&1; then
    pass "Docker image present: $IMAGE"
  else
    fail "Docker image missing: $IMAGE (docker pull $IMAGE)"
  fi
else
  info "Docker not running — skip image check"
fi

# 3) Keychain item exists (not reading value into logs beyond existence)
if security find-generic-password -a "$USER" -s "jira-mcp-token" >/dev/null 2>&1; then
  pass "Keychain item jira-mcp-token exists"
else
  info "Keychain item jira-mcp-token not found (run setup if expected)"
fi

# 4) Launcher executable
if [[ -x "$ROOT/scripts/macos/run-jira-mcp.sh" ]]; then
  pass "run-jira-mcp.sh is executable"
else
  fail "run-jira-mcp.sh missing or not executable"
fi

# 5) Kontext doctor when installed
if command -v kontext >/dev/null 2>&1; then
  if kontext doctor; then
    pass "kontext doctor"
  else
    fail "kontext doctor reported problems"
  fi
else
  info "kontext not on PATH — recommended but optional"
fi

echo
if [[ "$FAIL" -eq 0 ]]; then
  echo "Smoke verify finished with no failures."
  echo "In your agent(s), confirm only the enabled Jira tools appear for jira-readonly / jira."
  exit 0
fi
echo "Smoke verify reported failures."
exit 1
