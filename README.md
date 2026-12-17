# jira-mcp-toolkit

A toolkit that lets your AI coding agents read and, if you allow it, update Jira safely from your own machine. Jira keys are encrypted and stored securely, out of reach from the agent.

How it works. Your **scoped** Atlassian API token is stored as a **Docker MCP Toolkit secret**, not in a config file. Your agents reach Jira through `docker mcp gateway run`, and only that command passes the secret into the container where the Jira server runs. By default an agent can search tickets, read them, and fetch Development panel / field / version metadata. Write access is optional. You can set this up for Cursor, Claude Code, VS Code, or any mix of them, and you can add [Kontext](https://kontext.security) for extra guardrails.

A few terms you'll see throughout:

- **MCP (Model Context Protocol)** is an open standard that lets an AI app call outside "tools", such as "search Jira" or "get issue SUB-123", in a consistent way. An **MCP server** is the small program that provides those tools.
- **Docker MCP Toolkit** is a Docker Desktop feature that adds the `docker mcp` command. With it you can run MCP servers in containers, store their secrets, and group them into profiles.
- A **secret** is a value such as an API token that Docker MCP Toolkit stores separately from your config files. It only hands the secret to the container that needs it, at the moment it starts.
- A **profile** is a named Docker MCP setup. It says which MCP server to run, which settings to use (for example your Jira URL and email), and which tools to expose. This repo creates two profiles: `jira_readonly` and `jira`.
- The **gateway** (`docker mcp gateway run`) is the process your AI app actually launches. It reads a profile, starts the Jira server container, passes the secret into it, and forwards the AI app's tool calls to it.
- A **scoped API token** is an Atlassian API token restricted to the permissions ("scopes") you pick when you create it.

[Kontext](https://kontext.security) is a security layer for AI coding agents. It watches which tools an agent tries to use, including MCP calls, and records what it decides about each one. Once you switch on enforce mode, it can also block risky actions. This repo recommends Kontext, but setup works fine without it. Docs: [quickstart](https://docs.kontext.security/getting-started/quickstart).

This repo stands alone. It doesn't change any of your other projects.

## Install a release

Install from a **release** rather than the latest `main` branch. A release is a named, tested snapshot of this toolkit (for example `v1.0.0`). That way everyone on your team runs the same version.

```bash
git clone git@github.com:gonogo/jira-mcp-toolkit.git
cd jira-mcp-toolkit
git checkout v1.0.0   # or another release tag from the Releases page
```

Then continue with [Quick start](#quick-start) below. When setup starts, it prints `Version: v…` so you can check you're on the release you expected.

Available releases: [Releases](https://github.com/gonogo/jira-mcp-toolkit/releases). Maintainers cutting a new one: [docs/releasing.md](docs/releasing.md).

## Prerequisites

- **Docker Desktop** with **MCP Toolkit** enabled. Running `docker mcp version` in a terminal must work.
- **Python 3** (macOS only). The macOS setup script uses it to edit agent JSON config files safely. Windows setup is pure PowerShell and does not need Python.
- A **scoped** Atlassian API token (see below).

You can check the Docker part like this:

```bash
docker info          # is Docker Desktop running?
docker mcp version   # is MCP Toolkit enabled?
```

## Quick start

1. **Create a scoped Atlassian API token** at [id.atlassian.com → Security → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens). Choose **Create API token with scopes**, then pick the app **Jira**.
   - **Readonly** (the default): classic scopes `read:jira-work` and `read:jira-user`.
   - **Writes** (an optional profile): classic scopes `read:jira-work`, `write:jira-work` and `read:jira-user`.
   - Choose a short expiry. Do **not** grant delete or admin scopes.

   "Classic" scopes are Atlassian's broad, older-style permissions, such as `read:jira-work`. The alternative is a long list of fine-grained "granular" scopes. One classic scope covers every API call these tools need.

2. **Run setup from the repo root** (the top-level folder of this repo). Paste the token when asked. It goes into Docker MCP secrets, not a config file. Setup then does the following for you:
   - It asks for the site URL you use in your browser, for example `https://yourcompany.atlassian.net`.
   - It looks up your site's **Cloud ID**, the unique ID Atlassian gives every Jira Cloud site.
   - It builds the **gateway URL** that scoped tokens require, `https://api.atlassian.com/ex/jira/<cloudId>`, and saves it in your Docker MCP profiles. (This is Atlassian's API gateway, which is a different thing from the Docker MCP gateway.)
   - It **checks** your email and token with a live call to Jira's `/myself` endpoint, which returns your own user record, so you know the credentials work before anything else happens.
   - If you have both the `jira` and `jira-readonly` setups, it keeps their settings in sync.

Full token steps and troubleshooting: [Scoped API tokens](docs/guide.md#scoped-api-tokens).

**macOS**

```bash
./scripts/macos/setup.sh
```

**Windows** (PowerShell)

```powershell
.\scripts\windows\setup.ps1
```

Setup is an interactive wizard that runs in your terminal. Press Enter to keep a default. Menus let you pick the tool profile and which agents to set up. In order, it:

1. Checks that `docker mcp` works.
2. Downloads the pinned Jira MCP Docker image.
3. Saves your token as the Docker MCP secret `jira-mcp-atlassian.api_token`.
4. Creates the Docker MCP profiles.
5. Points each agent's config at `docker mcp gateway run`, after saving a timestamped backup of the config.
6. Offers to install Kontext.

Pinned image (interim fork with Cloud attachment embeds): `ghcr.io/gonogo/mcp-atlassian:embed-attachment@sha256:19846ec8ef2411571392df4740eb656550f39804378b6695bb050f63ab85f412`. "Pinned" means the exact version and content fingerprint are fixed, so every install gets the same image. See [Why this pinned Docker image](docs/guide.md#why-this-exact-docker-image) for why this digest was chosen, the upstream PR, and how to re-pin to official `sooperset/mcp-atlassian` after merge.

## Defaults

Setup asks for your site URL and project filter (required; no Enter defaults). Copy the site URL from the browser address bar while Jira is open (`https://<your-site>.atlassian.net`). The project key is the ticket prefix — for example `SUB` in `SUB-123` — visible on any issue key or URL, or under **Projects** in Jira.

| Setting | Value |
|---|---|
| Site URL (browser) | You enter it (e.g. `https://yourcompany.atlassian.net`) |
| `JIRA_URL` (Docker MCP profile config) | `https://api.atlassian.com/ex/jira/<cloudId>` (resolved from the site) |
| `JIRA_PROJECTS_FILTER` | You enter it (e.g. `SUB`) |
| Readonly tools | search / get issue / Development panel / fields / versions, plus `jira_download_attachments`, `jira_get_issue_images`, `jira_get_attachment_reference` |
| Write tools (opt-in) | plus create / update / comment / transition / `jira_embed_attachment` / `jira_remove_description_media` |

`JIRA_PROJECTS_FILTER` limits the agent to the Jira projects you list. A project is identified by its **project key**, the prefix on its ticket numbers, so `SUB` is the key in `SUB-123`. "Transition" means moving a ticket through its workflow, for example from "To Do" to "In Progress".

## Layout

```
VERSION                    Toolkit SemVer (printed by setup / smoke-verify)
CHANGELOG.md               Release notes
AGENTS.md                  Maintainer notes (keep Python/PowerShell helpers in sync)
templates/docker-mcp/      Server YAML + example gateway agent entries
scripts/configure-docker-mcp.py   Install YAML + upsert Docker MCP profiles (macOS)
scripts/merge-mcp.py       Safely merges into mcp.json / .claude.json (macOS)
scripts/macos/             setup, store-token
scripts/windows/           setup, store-token, smoke-verify, configure + merge helpers
scripts/smoke-verify.sh    Post-setup checks (macOS-oriented)
docs/guide.md              Plain-English guide
docs/releasing.md          How to cut a GitHub Release
```

Some notes on the layout:

- The **server YAML** (`templates/docker-mcp/jira-mcp-atlassian.yaml`) describes the Jira MCP server to Docker MCP Toolkit: which image to run, which secret it needs, which settings it takes, and which hosts it may contact.
- To **upsert** means to create something if it doesn't exist, or update it if it does.
- `store-token` lets you replace the stored secret later without running the whole setup again.
- `smoke-verify` runs quick sanity checks after setup.

## Docs

See **[docs/guide.md](docs/guide.md)** for:

- scoped tokens and which scopes to pick
- how Docker MCP Toolkit fits in
- choosing which agents to set up
- starting read-only and turning on writes later
- using Kontext (watch first, then enforce)
- why the Docker image is pinned
- fixing common problems

Maintainers cutting a new tag: **[docs/releasing.md](docs/releasing.md)**.

## Safety model (short)

1. **No tokens in config files.** The Docker MCP Gateway passes the secret into the container at start-up. Agents never see or materialise the token.
2. **Scoped tokens and the Atlassian gateway URL.** The token has only the permissions it needs (this is called "least privilege"), and API calls go through `api.atlassian.com/ex/jira/<cloudId>`.
3. **Only allowed tools.** An **allowlist** blocks everything that isn't explicitly listed. Here it's applied twice: by `ENABLED_TOOLS` inside the container, and by the tool allowlist in each Docker MCP profile. The default is read-only.
4. **Pinned image and a host allowlist.** `sooperset/mcp-atlassian` is pinned by digest. The gateway runs the container with `no-new-privileges`, a Docker setting that stops processes inside the container from gaining extra privileges. `allowHosts` limits the container's network access to `api.atlassian.com`.
5. **[Kontext](https://kontext.security) is recommended.** Run it in watch mode first, then switch to enforce. You can skip it and still install.
