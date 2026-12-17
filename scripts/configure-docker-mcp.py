#!/usr/bin/env python3
"""Install the hardened Jira MCP server YAML and upsert Docker MCP profiles.

Requires Docker Desktop MCP Toolkit (`docker mcp`).

Usage:
  configure-docker-mcp.py \\
    --repo-root PATH \\
    --jira-url URL \\
    --jira-username EMAIL \\
    --projects-filter KEYS \\
    [--readonly] [--write] \\
    [--sync-sibling]

Profile IDs (Docker MCP): jira_readonly, jira
Agent mcp.json keys stay: jira-readonly, jira
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

SERVER_NAME = "jira-mcp-atlassian"
SERVER_YAML_NAME = "jira-mcp-atlassian.yaml"
SECRET_NAME = "jira-mcp-atlassian.api_token"

READONLY_TOOLS = (
    "jira_search,jira_get_issue,"
    "jira_get_issue_development_info,jira_get_issues_development_info,"
    "jira_search_fields,jira_get_project_versions,"
    "jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference"
)
WRITE_TOOLS = (
    "jira_search,jira_get_issue,"
    "jira_get_issue_development_info,jira_get_issues_development_info,"
    "jira_search_fields,jira_get_project_versions,"
    "jira_download_attachments,jira_get_issue_images,jira_get_attachment_reference,"
    "jira_create_issue,jira_update_issue,jira_add_comment,jira_transition_issue,"
    "jira_embed_attachment,jira_remove_description_media"
)

# Docker MCP profile id -> (agent key, tools csv, tool name list)
PROFILES = {
    "jira_readonly": (
        "jira-readonly",
        READONLY_TOOLS,
        [
            "jira_search",
            "jira_get_issue",
            "jira_get_issue_development_info",
            "jira_get_issues_development_info",
            "jira_search_fields",
            "jira_get_project_versions",
            "jira_download_attachments",
            "jira_get_issue_images",
            "jira_get_attachment_reference",
        ],
    ),
    "jira": (
        "jira",
        WRITE_TOOLS,
        [
            "jira_search",
            "jira_get_issue",
            "jira_get_issue_development_info",
            "jira_get_issues_development_info",
            "jira_search_fields",
            "jira_get_project_versions",
            "jira_download_attachments",
            "jira_get_issue_images",
            "jira_get_attachment_reference",
            "jira_create_issue",
            "jira_update_issue",
            "jira_add_comment",
            "jira_transition_issue",
            "jira_embed_attachment",
            "jira_remove_description_media",
        ],
    ),
}


def run(cmd: list[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, check=check, text=True, capture_output=True)


def require_docker_mcp() -> None:
    try:
        proc = run(["docker", "mcp", "version"], check=False)
    except FileNotFoundError as exc:
        raise SystemExit(
            "docker not found. Install Docker Desktop, enable MCP Toolkit, then re-run."
        ) from exc
    if proc.returncode != 0:
        raise SystemExit(
            "docker mcp is unavailable. In Docker Desktop enable MCP Toolkit "
            "(Settings → Beta features / MCP Toolkit), restart Docker, then re-run.\n"
            f"{proc.stderr or proc.stdout}"
        )


def catalogs_dir() -> Path:
    return Path.home() / ".docker" / "mcp" / "catalogs"


def install_server_yaml(repo_root: Path) -> Path:
    src = repo_root / "templates" / "docker-mcp" / SERVER_YAML_NAME
    if not src.is_file():
        raise SystemExit(f"Missing server YAML: {src}")
    dest_dir = catalogs_dir()
    dest_dir.mkdir(parents=True, exist_ok=True)
    dest = dest_dir / SERVER_YAML_NAME
    shutil.copy2(src, dest)
    print(f"Installed server YAML: {dest}")
    return dest


def profile_exists(profile_id: str) -> bool:
    proc = run(["docker", "mcp", "profile", "list"], check=False)
    if proc.returncode != 0:
        return False
    for line in proc.stdout.splitlines():
        parts = line.split()
        if parts and parts[0] == profile_id:
            return True
    return False


def ensure_profile(profile_id: str) -> None:
    if profile_exists(profile_id):
        print(f"Profile exists: {profile_id}")
        return
    run(["docker", "mcp", "profile", "create", "--name", profile_id])
    print(f"Created profile: {profile_id}")


def ensure_server_on_profile(profile_id: str) -> None:
    # file:// relative names resolve under ~/.docker/mcp/catalogs/
    proc = run(
        [
            "docker",
            "mcp",
            "profile",
            "server",
            "add",
            profile_id,
            "--server",
            f"file://{SERVER_YAML_NAME}",
        ],
        check=False,
    )
    out = (proc.stdout or "") + (proc.stderr or "")
    if proc.returncode != 0 and "not found" in out.lower():
        raise SystemExit(f"Failed to add server to {profile_id}:\n{out}")
    # Non-zero can still mean "replaced" on some versions; show output.
    if out.strip():
        print(out.strip())
    print(f"Server {SERVER_NAME} on profile {profile_id}")


def set_profile_config(
    profile_id: str,
    *,
    jira_url: str,
    jira_username: str,
    projects_filter: str,
    enabled_tools: str,
) -> None:
    args = [
        "docker",
        "mcp",
        "profile",
        "config",
        profile_id,
        "--set",
        f"{SERVER_NAME}.jira_url={jira_url}",
        "--set",
        f"{SERVER_NAME}.jira_username={jira_username}",
        "--set",
        f"{SERVER_NAME}.projects_filter={projects_filter}",
        "--set",
        f"{SERVER_NAME}.enabled_tools={enabled_tools}",
    ]
    proc = run(args)
    if proc.stdout.strip():
        print(proc.stdout.strip())
    print(f"Configured {profile_id}")


def set_profile_tools(profile_id: str, tool_names: list[str]) -> None:
    # Start from a clean allowlist for this server.
    run(
        [
            "docker",
            "mcp",
            "profile",
            "tools",
            profile_id,
            "--disable-all",
            SERVER_NAME,
        ],
        check=False,
    )
    enable_args: list[str] = [
        "docker",
        "mcp",
        "profile",
        "tools",
        profile_id,
    ]
    for name in tool_names:
        enable_args.extend(["--enable", f"{SERVER_NAME}.{name}"])
    proc = run(enable_args)
    if proc.stdout.strip():
        print(proc.stdout.strip())
    print(f"Tool allowlist on {profile_id}: {', '.join(tool_names)}")


def disable_dynamic_tools() -> None:
    proc = run(["docker", "mcp", "feature", "disable", "dynamic-tools"], check=False)
    out = ((proc.stdout or "") + (proc.stderr or "")).strip()
    if out:
        print(out)
    else:
        print("Ensured experimental feature dynamic-tools is disabled")


def sync_shared_config(
    *,
    jira_url: str,
    jira_username: str,
    projects_filter: str,
    skip: set[str],
) -> list[str]:
    """Refresh shared fields on sibling profiles that already exist."""
    synced: list[str] = []
    for profile_id, (_agent, tools, tool_names) in PROFILES.items():
        if profile_id in skip:
            continue
        if not profile_exists(profile_id):
            continue
        ensure_server_on_profile(profile_id)
        set_profile_config(
            profile_id,
            jira_url=jira_url,
            jira_username=jira_username,
            projects_filter=projects_filter,
            enabled_tools=tools,
        )
        set_profile_tools(profile_id, tool_names)
        synced.append(profile_id)
    return synced


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", required=True, type=Path)
    parser.add_argument("--jira-url", required=True)
    parser.add_argument("--jira-username", required=True)
    parser.add_argument("--projects-filter", required=True)
    parser.add_argument("--readonly", action="store_true")
    parser.add_argument("--write", action="store_true")
    parser.add_argument(
        "--sync-sibling",
        action="store_true",
        help="Also refresh shared config on the other profile if it already exists",
    )
    args = parser.parse_args()

    if not args.readonly and not args.write:
        raise SystemExit("Specify --readonly and/or --write")

    require_docker_mcp()
    install_server_yaml(args.repo_root.resolve())
    disable_dynamic_tools()

    selected: set[str] = set()
    if args.readonly:
        selected.add("jira_readonly")
    if args.write:
        selected.add("jira")

    for profile_id in selected:
        _agent, tools, tool_names = PROFILES[profile_id]
        ensure_profile(profile_id)
        ensure_server_on_profile(profile_id)
        set_profile_config(
            profile_id,
            jira_url=args.jira_url,
            jira_username=args.jira_username,
            projects_filter=args.projects_filter,
            enabled_tools=tools,
        )
        set_profile_tools(profile_id, tool_names)

    if args.sync_sibling:
        synced = sync_shared_config(
            jira_url=args.jira_url,
            jira_username=args.jira_username,
            projects_filter=args.projects_filter,
            skip=selected,
        )
        if synced:
            print("Synced sibling profile(s): " + ", ".join(synced))

    print(f"Secret name (set separately): {SECRET_NAME}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
