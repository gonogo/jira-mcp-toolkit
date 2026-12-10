#!/usr/bin/env bash
# Non-interactive smoke checks for a workstation after setup (macOS-oriented).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMAGE="${MCP_ATLASSIAN_IMAGE:-ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b}"
SECRET_NAME="${JIRA_MCP_SECRET_NAME:-jira-mcp-atlassian.api_token}"
SERVER_YAML="$ROOT/templates/docker-mcp/jira-mcp-atlassian.yaml"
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
        if "TOKEN" in k.upper() and isinstance(v, str) and len(v) > 20:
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

# 1b) Agent entries must use docker mcp gateway run (no legacy wrappers / env blocks)
check_gateway_launch() {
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
expected = {
    "jira-readonly": ["mcp", "gateway", "run", "--profile", "jira_readonly"],
    "jira": ["mcp", "gateway", "run", "--profile", "jira"],
}
for name, want_args in expected.items():
    entry = servers.get(name)
    if not isinstance(entry, dict):
        continue
    checked += 1
    cmd = str(entry.get("command") or "")
    args = entry.get("args") or []
    if cmd != "docker" or list(args) != want_args:
        bad.append(f"{name}: command={cmd!r} args={args!r}")
    if entry.get("env"):
        bad.append(f"{name}: unexpected env block (config belongs in Docker MCP profile)")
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
    pass "agent entries use docker mcp gateway run in $file (or no jira entries)"
  elif [[ $status -eq 2 ]]; then
    info "could not parse $file for gateway launch check"
  else
    fail "jira agent entries must be docker mcp gateway run --profile … in $file${detail:+ — $detail}"
  fi
}

check_gateway_launch "$HOME/.cursor/mcp.json"
check_gateway_launch "$HOME/.claude.json"
check_gateway_launch "$HOME/Library/Application Support/Code/User/mcp.json"

# 2) Docker + MCP Toolkit
if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
  if docker mcp version >/dev/null 2>&1; then
    pass "docker mcp available ($(docker mcp version 2>/dev/null | tr -d '\n'))"
  else
    fail "docker mcp unavailable — enable MCP Toolkit in Docker Desktop"
  fi
  if docker image inspect "$IMAGE" >/dev/null 2>&1; then
    pass "Docker image present: $IMAGE"
  else
    fail "Docker image missing: $IMAGE (docker pull $IMAGE)"
  fi
  if docker mcp secret ls 2>/dev/null | grep -Fq "$SECRET_NAME"; then
    pass "Docker MCP secret $SECRET_NAME exists"
  else
    info "Docker MCP secret $SECRET_NAME not found (run setup if expected)"
  fi
  if docker mcp profile list 2>/dev/null | awk '{print $1}' | grep -Eq '^(jira_readonly|jira)$'; then
    pass "Docker MCP profile jira_readonly and/or jira exists"
  else
    info "Docker MCP profiles jira_readonly/jira not found (run setup if expected)"
  fi
else
  info "Docker not running — skip Toolkit/image checks"
fi

# 3) Server YAML pin
if [[ -f "$SERVER_YAML" ]]; then
  if grep -Fq "$IMAGE" "$SERVER_YAML"; then
    pass "server YAML pins expected image digest"
  else
    fail "server YAML missing expected image pin: $IMAGE"
  fi
else
  fail "missing $SERVER_YAML"
fi

# 4) Legacy wrappers must be gone
if [[ -e "$ROOT/scripts/macos/run-jira-mcp.sh" ]]; then
  fail "legacy run-jira-mcp.sh still present"
else
  pass "legacy macOS launcher removed"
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
