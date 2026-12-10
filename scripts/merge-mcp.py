#!/usr/bin/env python3
"""Key-scoped merge of MCP server entries into a client config file with backup.

Usage:
  merge-mcp.py --config PATH --servers-key mcpServers|servers \\
    --entries PATH.json [--vscode-stdio]

PATH.json is an object of server-name -> server definition (no wrapper key).
Only those keys are added/replaced; other servers are left alone.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from datetime import datetime, timezone
from pathlib import Path


def load_json(path: Path) -> dict:
    if not path.exists():
        return {}
    text = path.read_text(encoding="utf-8").strip()
    if not text:
        return {}
    data = json.loads(text)
    if not isinstance(data, dict):
        raise SystemExit(f"{path}: expected a JSON object at the top level")
    return data


def backup(path: Path) -> Path | None:
    if not path.exists():
        return None
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    bak = path.with_name(f"{path.name}.bak.{stamp}")
    shutil.copy2(path, bak)
    return bak


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--servers-key", required=True, choices=("mcpServers", "servers"))
    parser.add_argument("--entries", required=True, type=Path)
    parser.add_argument(
        "--vscode-stdio",
        action="store_true",
        help="Ensure each entry has type=stdio (VS Code user mcp.json)",
    )
    args = parser.parse_args()

    entries = load_json(args.entries)
    if not entries:
        print(f"No server entries in {args.entries}", file=sys.stderr)
        return 1

    if args.vscode_stdio:
        for name, entry in entries.items():
            if not isinstance(entry, dict):
                raise SystemExit(f"entry {name!r} must be an object")
            entry.setdefault("type", "stdio")

    config = load_json(args.config)
    servers = config.get(args.servers_key)
    if servers is None:
        servers = {}
    elif not isinstance(servers, dict):
        raise SystemExit(f"{args.config}: {args.servers_key!r} must be an object")

    bak = backup(args.config)
    if bak:
        print(f"Backup: {bak}")

    for name, entry in entries.items():
        servers[name] = entry
        print(f"Merged server key: {name}")

    config[args.servers_key] = servers
    args.config.parent.mkdir(parents=True, exist_ok=True)
    args.config.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote: {args.config}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
