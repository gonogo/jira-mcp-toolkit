# Hardened Jira MCP: a plain-English guide

## What this is, in one paragraph

This repo sets up a way for AI coding assistants (Cursor, Claude Code and VS Code) to read your Jira tickets and, if you choose, change them. It does this through an **MCP server**. MCP stands for **Model Context Protocol**, an open standard that lets an AI assistant call outside "tools", such as "search Jira" or "open issue SUB-123", in a consistent way. An **MCP server** is the small program that provides those tools. The AI app, called the **MCP client**, starts the server and talks to it.

In this repo the AI app doesn't start the Jira server directly. It starts the **Docker MCP Gateway** with the command `docker mcp gateway run`. The gateway is part of **Docker MCP Toolkit**, a Docker Desktop feature that adds the `docker mcp` command for running MCP servers in containers, storing their secrets, and grouping them into **profiles** (named sets of servers, settings and allowed tools). The gateway reads a profile, starts the Jira MCP server in a Docker container, and passes your AI app's requests through to it.

"Hardened" means the setup is deliberately locked down in three ways:

1. **Your scoped Atlassian API token never sits in a plain-text config file.** A **scoped API token** is a long secret string limited to the permissions you choose. Anyone who has it can act as you in Jira, within those permissions. The token is stored as a **Docker MCP Toolkit secret** called `jira-mcp-atlassian.api_token`. A secret is a value Docker MCP Toolkit keeps outside your config files and hands only to the container that needs it. The **MCP Gateway** (`docker mcp gateway run`) passes it into the container when the container starts. Your AI app never sees the token, and the token never shows up in the app's own environment.
2. **The MCP server runs inside a Docker container that the gateway manages.** The container uses a **pinned** image digest, a fixed fingerprint of the exact image contents. An `allowHosts` rule means it can only make network connections to `api.atlassian.com:443` (port 443 is HTTPS). The gateway also applies `no-new-privileges`, which stops processes in the container from gaining extra permissions, and caps CPU and memory. See [Gateway container hardening](#gateway-container-hardening) for exactly what is and isn't applied.
3. **Only a short list of tools is switched on.** This is called an **allowlist**: everything is blocked unless it's explicitly allowed. The filtering happens twice. First, the `ENABLED_TOOLS` setting inside `sooperset/mcp-atlassian` (the Jira MCP server) controls which tools the server offers. Second, each Docker MCP profile has its own tool allowlist. By default the assistant can search for issues, read them, fetch Development panel (linked PRs/branches), field definitions, project versions, and view or download attachments and images.

It's **local**. Everything runs on your own computer, not through a hosted cloud service.

---

## What you get

| Piece | What it does |
|---|---|
| `jira-readonly` (default) | An MCP server entry that can search for issues, open them, read Development panel / fields / versions, and download or view attachments and images. It can't change anything. Agent key `jira-readonly` → Docker MCP profile `jira_readonly`. |
| `jira` (you choose to add it) | A second MCP server entry that can also create and update issues, add comments, **transition** issues, and **embed** uploaded files into Cloud descriptions. Transitioning means moving an issue through its workflow, for example from "To Do" to "In Progress". Agent key `jira` → Docker MCP profile `jira`. |
| Docker MCP secret | Stores your token as `jira-mcp-atlassian.api_token`. The token is never written into config files. |
| Docker MCP Gateway | Agents run `docker mcp gateway run --profile …`. The gateway starts the pinned container and injects the secret. |
| Kontext (recommended) | An optional security layer that watches what the AI assistant tries to do. It can start by just observing and later block risky actions. |

The table has two kinds of names, and it helps to keep them apart:

- The **agent key** (`jira-readonly`, `jira`) is the name the server appears under in your AI app's config file. It's also the name you use when talking to the assistant, as in "Using jira-readonly, …".
- The **Docker MCP profile** (`jira_readonly`, `jira`) is the Docker-side setup the gateway loads. Note the underscore in `jira_readonly`. The profile holds the Jira connection settings and the tool allowlist.

Together, the two `jira-*` entries give you two versions of the same Jira server with different tool allowlists. This guide calls them **profiles**.

During setup you'll be asked for your Jira **site URL** and a **project filter** (both required; there are no Enter defaults).

- Copy the **site URL** from the browser address bar while Jira is open. It looks like `https://<your-site>.atlassian.net` (for example `https://yourcompany.atlassian.net`).
- Setup looks up your site's **Cloud ID**, the unique ID Atlassian gives each Jira Cloud site. It uses that to build the Atlassian **gateway** URL that scoped tokens require, and saves it in each Docker MCP profile. (Atlassian's API gateway is a separate thing from the Docker MCP Gateway.)
- The project filter limits the assistant to certain Jira projects. Each project has a short **project key**, the prefix on its ticket numbers, so `SUB` is the key in `SUB-123`. Find it on any issue key or in the issue URL, or under **Projects** in Jira (project list / project settings).

The API URL stored as profile config `jira_url` is always the gateway form: `https://api.atlassian.com/ex/jira/<cloudId>`.

---

## Scoped API tokens

This toolkit assumes you're using a **scoped** Atlassian API token, which Atlassian also calls an API token **with scopes**. A scoped token can only do what the permissions ("scopes") you picked at creation time allow. One catch trips people up: scoped tokens only work through Atlassian's API **gateway**, not through your normal browser site URL.

| Kind of URL | Example | Use with scoped token? |
|---|---|---|
| Site (browser) | `https://yourcompany.atlassian.net` | No — typically `401 Unauthorized` |
| Gateway (API) | `https://api.atlassian.com/ex/jira/<cloudId>` | Yes |

Setup handles this for you. It asks for the site URL, fetches `https://<site>/_edge/tenant_info` to read your `cloudId`, and saves the gateway URL in the Docker MCP profile. If the lookup fails, you can open that `tenant_info` page in a browser and copy the ID yourself. It's a **UUID**, a long identifier like `1a2b3c4d-....`. For example:

```bash
curl -s https://yourcompany.atlassian.net/_edge/tenant_info
# {"cloudId":"1a2b3c4d-5e6f-7a8b-9c0d-1e2f3a4b5c6d"}
```

### How to create the token

1. Open [id.atlassian.com → Security → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens).
2. Choose **Create API token with scopes**, not the plain "Create API token" option without scopes.
3. Give it a name you'll recognise, for example `jira-mcp-toolkit-readonly`.
4. Set a **short expiry** if your organisation allows it: days or months, not years. A token that expires soon does less harm if it leaks.
5. Select the app **Jira**.
6. Add the **classic** scopes listed below. Classic scopes are Atlassian's broader, older-style permissions, such as `read:jira-work`. Use them rather than a long list of fine-grained "granular" scopes, because one classic scope covers all the REST API calls these tools make.
7. Create the token, copy it (Atlassian only shows it once), and paste it when setup or `store-token` asks for it. Store it only as a Docker MCP secret. Never put it in `mcp.json` or paste it into a chat.

Official overview: [Manage API tokens for your Atlassian account](https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/).

### Which scopes to set

Use **classic** scopes:

| Profile you install | Classic scopes | What they allow |
|---|---|---|
| `jira-readonly` (default) | `read:jira-work`, `read:jira-user` | Search/get issues, Development panel, fields, versions; `read:jira-user` is required for `/myself` auth checks (setup + MCP) |
| `jira` (writes) or **both** | `read:jira-work`, `write:jira-work`, `read:jira-user` | Above, plus create/update issues, comments, and transitions |

`/myself` is a Jira API endpoint that returns the user record for whoever the credentials belong to. Both setup and the MCP server call it to check that your email and token work, which is why `read:jira-user` is needed even for read-only use.

Do **not** add delete or admin scopes. This repo's allowlist never exposes delete tools anyway, and a narrower token still limits the damage if it ever leaks.

If you add the write profile later, create a new token with the write scopes, then run setup again and choose to replace the Docker MCP secret. The old secret won't have the new permissions just because you changed your mind about which profile to use.

Authentication is still **email + token** using **HTTP Basic** auth, where your email is the username and the token is the password on every request. You don't need **OAuth** (the "log in with…" style of authorisation) for this toolkit.

---

## Before you start

1. **Install Docker Desktop, enable MCP Toolkit, and start it.** Docker Desktop is the app that runs Docker on macOS and Windows. MCP Toolkit is a Docker Desktop feature that adds the `docker mcp` command, which you use to run the gateway, manage secrets and manage profiles. Check both:

   ```bash
   docker info
   docker mcp version
   ```

   If `docker info` fails, Docker Desktop isn't running, so start it. If `docker mcp` isn't recognised, open Docker Desktop → **Settings → Beta features** (or **MCP Toolkit**), enable it, and restart Docker Desktop. Docs: [Use MCP Toolkit from the CLI](https://docs.docker.com/ai/mcp-catalog-and-toolkit/cli/).

2. **Create a scoped Atlassian API token** for your account email. See [Scoped API tokens](#scoped-api-tokens) above.

3. **Have your Jira site URL and email to hand.** The site URL is the address you see in your browser when using Jira, such as `https://yourcompany.atlassian.net`. Setup turns that into the Atlassian gateway URL automatically.

You **don't** need to change any other project repositories. This is a standalone personal tool. It only changes the settings of the AI apps on your machine, plus the Docker MCP profiles and secrets on that machine.

---

## Install on macOS

Open a terminal, go to the **repo root** (the top-level folder you cloned this repo into), and run the setup script:

```bash
cd ~/path/to/jira-mcp-toolkit
./scripts/macos/setup.sh
```

**Python 3** must be installed on macOS. The script uses it to configure Docker MCP profiles and to edit JSON config files safely.

Setup is an interactive wizard that runs in your terminal and walks through numbered steps. How to answer its prompts:

- Where a value appears in **[brackets]**, press **Enter** to keep that default. Only type a new value if you need something different.
- Email has no default, so you must type it.
- The profile is chosen from a numbered menu.
- Agents are chosen from a checklist: type a number to tick or untick an item, then press Enter to confirm.

The script will:

1. **Check that Docker and `docker mcp` work, then pull the pinned Docker image.** "Pull" means download the image from the registry.
2. **Ask for your site URL, email and project filter.** It looks up your Cloud ID and sets the profile's `jira_url` to the Atlassian gateway URL that scoped tokens need. Site URL and project filter have defaults; email does not.
3. **Ask which profile to install:** **readonly**, **writes**, or **both**. Pressing Enter keeps readonly. The next step shows the scopes that profile needs.
4. **Save your scoped token as the Docker MCP secret** `jira-mcp-atlassian.api_token`, or let you keep an existing one. You type the token at a hidden prompt, so nothing appears on screen. Setup then **calls Jira's `/myself` endpoint** with that token against the gateway URL, and it won't continue until that check succeeds.
5. **Ask which AI apps to configure:** **cursor**, **claude**, **vscode**, or any combination from the checklist. Pressing Enter keeps cursor only.
6. **Install the server YAML, create the profiles, and update your agent configs.** It copies the server YAML (the file that describes the Jira MCP server to Docker MCP Toolkit) into `~/.docker/mcp/catalogs/`, creates or updates the Docker MCP profiles, then backs up and merges each agent's config so every selected app runs `docker mcp gateway run --profile …`. If you only install one profile, the other one (the "sibling") is kept in sync with your new settings where it already exists.
7. **Offer to install Kontext.** This is recommended but not required. Pressing Enter accepts the recommended Yes.

When it's finished, it prints a short summary of what it configured.

Then **fully quit and reopen** each AI app you configured. Closing the window isn't enough. Apps only read their MCP settings when they start.

---

## Install on Windows

Open **PowerShell** (Windows' built-in command shell), go to the repo root, and run:

```powershell
cd C:\path\to\jira-mcp-toolkit
.\scripts\windows\setup.ps1
```

The steps and the wizard work the same as on macOS, including the Cloud ID lookup and the scoped-token guidance. The token goes into **Docker MCP secrets**, and agents launch Jira through `docker mcp gateway run`. Windows setup is pure PowerShell — you do not need Python.

If you get an error saying scripts can't run, your PowerShell **execution policy** may be blocking it. That's a Windows setting that controls whether scripts are allowed to run. Check your organisation's guidance before changing it.

---

## Choosing which AI apps to set up

Each AI app keeps its MCP settings in its own JSON file. Inside that file, the list of MCP servers sits under a particular **top-level key** (a named section). The setup script needs to know both the file and the key.

| AI app | Config file | Section (key) the servers go under |
|---|---|---|
| Cursor | `~/.cursor/mcp.json` | `mcpServers` |
| Claude Code | `~/.claude.json` (the user-wide `mcpServers` section, which applies to all projects) | `mcpServers` |
| VS Code | macOS: `~/Library/Application Support/Code/User/mcp.json`<br>Windows: `%APPDATA%\Code\User\mcp.json` | `servers`, and each entry also gets `"type": "stdio"` |

A few notes on this table:

- `~` means your home folder, for example `/Users/yourname` on macOS.
- `%APPDATA%` is a Windows shortcut for your app-data folder, usually `C:\Users\yourname\AppData\Roaming`.
- **`stdio`** stands for "standard input/output". It means the AI app starts the MCP server as a local program and talks to it through that program's input and output streams, not over a network connection. In this setup the local program is `docker mcp gateway run`. VS Code needs this stated explicitly.

To give you a feel for it, a Cursor entry looks roughly like this. The exact contents come from `templates/docker-mcp/`:

```json
{
  "mcpServers": {
    "jira-readonly": {
      "command": "docker",
      "args": ["mcp", "gateway", "run", "--profile", "jira_readonly"]
    }
  }
}
```

There's **no token** and **no Jira `env` block** in there. The connection settings (Jira URL, email, project filter, allowed tools) live in the Docker MCP profile, and the gateway passes the secret into the container when it starts. You can see what a profile contains with:

```bash
docker mcp profile show jira_readonly
```

Some setup work happens **only once**, whichever apps you pick: pulling the Docker image, storing the secret, configuring the Docker MCP profiles, offering Kontext, and choosing the tool profile. The **backup and merge** step happens **once for each app you pick**. Any other MCP servers already in those files are left alone.

---

## Start read-only, add writes only if you need them

Start with **`jira-readonly`**. It covers everyday questions like "find the ticket about the login bug" or "what does SUB-123 say?", plus Development panel / field / version lookups when those APIs succeed for your token.

Install the **`jira`** profile (the one that can make changes) only when you actually need the assistant to create or edit issues. Even then:

- **Use a scoped API token with `read:jira-work`, `write:jira-work`, and `read:jira-user` only** — no delete or admin scopes — so the token itself can't delete things even if something goes wrong.
- **Keep Kontext running in Enforce mode** (explained in the next section) once you've finished the initial observation period.
- **Remember that Jira has no recycle bin for deleted issues.** This setup doesn't include any delete tools, but a bad edit, such as overwriting a description or moving many tickets to the wrong status, can still cause real trouble.

To add a profile or switch between them later, just run the setup script again.

---

## Kontext: watch first, then block

[Kontext](https://kontext.security) is a security product for AI coding assistants. It plugs into apps like Cursor and Claude Code and checks each **tool call** before it runs. A tool call is a single action the AI wants to take, such as running a shell command or calling an MCP tool. Kontext then allows or blocks the call according to your **workspace policies** (your rules). Getting-started docs: [Kontext quickstart](https://docs.kontext.security/getting-started/quickstart).

Kontext has two modes that matter here:

- **Observe mode:** nothing is blocked. Kontext only records what it *would* have blocked, so you can see whether your rules are sensible before they get in your way.
- **Enforce mode:** the rules are applied, and calls that break them are actually blocked.

Kontext is **recommended, not required**. Setup works fine without it.

How to roll it out:

1. Install it, then run `kontext setup` to connect it to your AI apps and `kontext doctor` to run a health check.
2. Leave your workspace in **Observe** mode for a few days and review what would have been blocked.
3. When the results look right (nothing important would break and the risky actions get caught), switch your policies to **Enforce**.

Once you're enforcing, these are useful things to block:

- **Delete-style MCP tools.** This repo doesn't expose any, but other MCP servers you have installed might.
- **Bulk issue updates,** where one action changes many tickets.
- **Shell commands that try to dig out secrets.** For example, printing **environment variables**, `docker inspect` / `docker exec`, or reading from the OS key store / Docker MCP secret store.

**macOS install**, using Homebrew (a popular macOS package manager):

```bash
brew install --cask kontext-security/tap/kontext
kontext setup
kontext doctor
```

**Windows install:** download the signed release from the Kontext CLI project. "Signed" means it has a digital signature proving who published it. Put `kontext.exe` in a folder on your **PATH**, which is the list of folders Windows searches when you type a command name. Then run:

```powershell
kontext setup
kontext doctor
```

---

## Day-to-day use

- **For looking things up,** ask the assistant to use the `jira-readonly` tools. For example: "Using jira-readonly, summarise SUB-123 and list its open sub-tasks."
- **For changes,** ask it to use the `jira` server, if you installed it. For example: "Using jira, add a comment to SUB-123 saying the fix is deployed."
- **Attachments and screenshots.** The container cannot read host file paths, so uploads must use `jira_update_issue` with `attachments_base64` (filename + base64 content), not a local path in `attachments`. Markdown `![…](…)` does **not** inline images on Jira Cloud (that form is how media often *reads back*, not how you write it). Cloud workflow: (1) update description text with `jira_update_issue`; use `replace_description_media=true` when the rewrite should drop prior description images; (2) place or replace wanted images with `jira_embed_attachment` (`after_heading`, `replace_same_filename`, `layout`), or pass `attachments_base64` to upload and embed in one step; (3) clear leftover orphans with `jira_remove_description_media` (by filename / media_id, or `remove_all`). Verify embeds via the description ADF, not `renderedFields` HTML attachment URLs (those can lag). Prefer `**Background**` over `**_Background_**` for section labels unless italic was intentional. Use `jira_get_issue_images` / `jira_download_attachments` to view existing files.
- **Exact description control (ADF round-trip).** Markdown remains the default for create/update. For full control on Cloud, fetch with `jira_get_issue` and `description_format=adf`, edit the returned document object, then pass it back as `fields.description` in `jira_update_issue` (no Markdown conversion). Create can take the same ADF object via `additional_fields`. Prefer `jira_embed_attachment` / `jira_remove_description_media` for routine media changes; use ADF when you need an exact document replace.
- **The token only ever passes from the gateway into the container.** Agent configs never contain it. To **rotate** the token (swap it for a new one, for example when it's about to expire), run the store-token script or re-run setup:

  ```bash
  ./scripts/macos/store-token.sh        # macOS
  ```

  ```powershell
  .\scripts\windows\store-token.ps1     # Windows
  ```

---

## Troubleshooting

| Symptom | What to check |
|---|---|
| The assistant has no Jira tools | Fully quit and restart the AI app. Then open its config file (see the table above) and check that the profile you expected is there and uses `docker mcp gateway run`. |
| `docker mcp` not found / unavailable | Enable MCP Toolkit in Docker Desktop, restart Docker, confirm `docker mcp version`. |
| `401 Unauthorized` / auth failures with a fresh token | This is almost always a **scoped token used with the wrong URL**. The profile's `jira_url` must be `https://api.atlassian.com/ex/jira/<cloudId>`, not `https://….atlassian.net`. Re-run setup so it looks up the Cloud ID and passes the `/myself` check. Also confirm that you used **Create API token with scopes** and included the scopes your profile needs. |
| `Unauthorized; scope does not match` | The token is valid but lacks a scope that call needs. For setup and `/myself`, include classic `read:jira-user` as well as `read:jira-work`. Create a new token, **replace** the Docker MCP secret, and re-run setup. Testing a new token with a one-off `curl` command does not update the stored secret. |
| `outside the configured JIRA_PROJECTS_FILTER or could not be verified` | Despite the wording, this is often a **disguised auth failure** (a 401), not a wrong project filter. Re-run setup so the credential check passes, then restart the agent. |
| Empty results or permission errors on search/get | The token may be missing `read:jira-work`, or your Atlassian user may lack the **Browse Projects** permission on that project. Check the scopes and the project filter. |
| Missing Docker MCP secret | From the repo root, run `./scripts/macos/store-token.sh` (macOS) or `.\scripts\windows\store-token.ps1` (Windows), or just run setup again. Confirm with `docker mcp secret ls`. |
| `could not store secret` / Keychain `-25299` (item already exists) | Docker MCP Toolkit stores secrets in the OS key store, and `secret set` fails if the name already exists. Setup and `store-token` remove the old secret before setting a new one. Manual workaround: run `docker mcp secret rm jira-mcp-atlassian.api_token`, then store it again. |
| Profile missing / wrong tools | Re-run setup, or re-run the platform configure helper with the same URL, email and filter flags: macOS `python3 scripts/configure-docker-mcp.py …`, Windows `.\scripts\windows\configure-docker-mcp.ps1 …`. Check with `docker mcp profile show jira_readonly` (or `jira`). |
| Cloud ID lookup failed during setup | Open `https://<your-site>.atlassian.net/_edge/tenant_info` in a browser, copy the `cloudId` UUID, and paste it when setup asks. |
| Docker errors | Is Docker Desktop running? Has the image been downloaded? You can download it manually with `docker pull ghcr.io/gonogo/mcp-atlassian:embed-attachment@sha256:9031ea1902dba0435a729d79741d822bbf8d03f9604b402a3ac7645b43b2b9e9` (interim fork pin; see below) |
| You want to undo a merge | Next to each config file there's a backup named like `mcp.json.bak.<timestamp>`. Copy it back over the config file, for example `cp ~/.cursor/mcp.json.bak.20261210-164800 ~/.cursor/mcp.json` |
| `kontext doctor` reports problems | Run `kontext setup` again. On macOS, after upgrading Kontext, try `kontext doctor --fix`. |
| You find a token written in a config file | That shouldn't happen and counts as a bug. Delete it from the file (or restore a clean backup), store the token only as a Docker MCP secret, and consider **revoking** the token (cancelling it in your Atlassian settings) and making a new one, since it was exposed. |
| Extra `mcp-*` tools appear next to Jira tools | These come from `dynamic-tools`, an experimental Docker MCP feature that adds the gateway's own management tools. Setup turns it off. Re-run setup, or run `docker mcp feature disable dynamic-tools`, then restart the agent. |

---

## Quick checks after installing

These are **smoke checks**: quick, basic tests to confirm nothing is obviously broken.

1. **Open each configured app's MCP config file.** Confirm the API token does **not** appear anywhere in plain text, and that the Jira entries use `docker mcp gateway run`.
2. **Check the Toolkit pieces:**

   ```bash
   docker mcp version
   docker mcp secret ls
   docker mcp profile list
   docker images ghcr.io/sooperset/mcp-atlassian
   ```

   In order, these confirm that:
   - MCP Toolkit is available.
   - The secret `jira-mcp-atlassian.api_token` exists. Only its name is listed, never its value.
   - Your `jira_readonly` (and, if installed, `jira`) profiles exist.
   - The pinned image has been downloaded.

3. **Optional dry run.** A dry run starts the server briefly, lists its tools, then exits, without connecting an AI app:

   ```bash
   docker mcp gateway run --profile jira_readonly --dry-run
   ```

   You should see only the allowlisted Jira tools: six for readonly (search, get issue, Development panel ×2, search fields, project versions).

4. **In the AI app, look at the tools listed for each Jira server.** Only the allowlisted tools should appear. `jira-readonly` should show search, get issue, Development panel, fields, and versions — no write tools.
5. **If you installed Kontext,** run `kontext doctor` and confirm it reports healthy.

The repo also includes a script that automates some of these checks: `./scripts/smoke-verify.sh` on macOS, or `.\scripts\windows\smoke-verify.ps1` on Windows.

---

## Why this exact Docker image

This repo does **not** use the `:latest` tag. On Docker, `:latest` just means "whatever the publisher uploaded most recently", so what you get can change without warning. Instead, the repo pins both a specific release **and** the image's content fingerprint:

`ghcr.io/gonogo/mcp-atlassian:embed-attachment@sha256:9031ea1902dba0435a729d79741d822bbf8d03f9604b402a3ac7645b43b2b9e9`

This is an **interim fork pin** of `sooperset/mcp-atlassian` that adds Cloud attachment embeds (`jira_embed_attachment` / Media Services UUID resolution). Upstream PR: https://github.com/sooperset/mcp-atlassian/pull/1983. When that merges and releases, re-pin to the official `ghcr.io/sooperset/mcp-atlassian:…@sha256:…` image with the normal bump procedure below. Until the fork image is published to GHCR, build it locally from the `gonogo/mcp-atlassian` `feature/jira-embed-attachment` branch.

Here's that name broken into parts:

- `ghcr.io`: the **registry**, the server the image is downloaded from. This one is GitHub Container Registry.
- `sooperset/mcp-atlassian`: the publisher's account and the image name.
- `:0.24.8`: the **tag**, a human-friendly version label.
- `@sha256:a62b…`: the **digest**, a unique fingerprint calculated from the image's exact contents.

With Docker MCP Toolkit, the gateway reads this pinned name from the `image:` field of the server YAML (`templates/docker-mcp/jira-mcp-atlassian.yaml`) whenever it starts the container.

### Why `sooperset/mcp-atlassian`

This is the open-source Atlassian MCP server that this toolkit wraps. You could instead use a hosted MCP service, or the Atlassian server packaged in Docker Hub's MCP catalog (a broad server with roughly 80 tools, including Confluence). Running this one yourself has three advantages:

- **Your API token stays on your machine.** It's passed in only by the MCP Gateway.
- **You can allowlist tools.** The `ENABLED_TOOLS` setting, plus the tool allowlists in the Docker MCP profiles, means the assistant only sees the tools you've approved.
- **You can limit where the container connects.** "Network egress" means outgoing network traffic. The `allowHosts` list in the server YAML restricts it to `api.atlassian.com:443`.

This repo deliberately does **not** use Docker Hub's packaged `atlassian` MCP catalog server. It exposes so many tools by default that it works against this repo's narrow allowlist approach.

### Gateway container hardening

When the gateway starts the server, it runs roughly this command (as observed with Docker MCP Toolkit):

```text
docker run --rm -i --init --security-opt no-new-privileges --cpus 1 --memory 2Gb …
```

On top of that it passes in the secret and the environment settings. It doesn't mount any folders from your computer, because this server YAML doesn't ask for any.

What those flags mean:

- `--rm`: delete the container when it stops.
- `-i`: keep standard input open, so the gateway can talk to the server over stdio.
- `--init`: run a tiny init process in the container that handles shutdown signals cleanly.
- `--security-opt no-new-privileges`: processes inside the container can't gain more privileges than they started with.
- `--cpus 1 --memory 2Gb`: cap the container at one CPU and 2 GB of memory.

The gateway **does** apply `no-new-privileges` and the resource limits. It does **not** currently apply:

- `--read-only`: make the container's filesystem read-only.
- `--tmpfs /tmp`: give it a temporary in-memory scratch folder.
- `--cap-drop=ALL`: remove all Linux "capabilities", the fine-grained privileges a process can hold.

Treat Kontext policies that block `docker inspect` and `docker exec` (commands that could let an agent look inside or run commands in the container) as part of your remaining defences. Keep relying on `ENABLED_TOOLS`, the profile tool allowlists, scoped tokens, and Jira's own permissions. Jira's permissions are **RBAC**, role-based access control: what your Jira user is allowed to do in each project.

### Why version `0.24.8`

`0.24.8` was chosen because it's a known-good release that includes important **security** fixes:

- **Never go below 0.22.0.** Earlier versions had an **SSRF** flaw. SSRF stands for **Server-Side Request Forgery**: an attacker tricks a server into making web requests on their behalf, which can reach internal systems the attacker couldn't reach directly. Here the flaw came from not checking the `icon_url` value properly. It's tracked as [CVE-2026-77245](https://www.cve.org/CVERecord?id=CVE-2026-77245) and [GHSA-6rrj-86cw-gg9j](https://github.com/sooperset/mcp-atlassian/security/advisories/GHSA-6rrj-86cw-gg9j). A **CVE** is a standard public ID for a known vulnerability. A **GHSA** is GitHub's own security advisory ID for the same kind of thing.
- **Prefer 0.24.8 or newer.** The [v0.24.8 release](https://github.com/sooperset/mcp-atlassian/releases/tag/v0.24.8) also fixes several later advisories. These cover how Markdown and Atlassian's storage format are handled, checks on proxy paths, ways the project filter could be bypassed, how sessions are tied to connections, and related issues.

Don't move to a newer version just because one exists. Treat every upgrade as a deliberate change made for a security or compatibility reason.

### Why the `@sha256:…` digest

A tag like `0.24.8` is only a label. The publisher, or someone who has compromised their account, can point it at different contents later. The digest is calculated from the image's actual bytes, so it can't be moved. Pinning the digest means every install gets exactly the same container contents that were checked when this repo was set up, until you change the pin on purpose.

As an analogy, the tag is like a file called `report-final.docx`, while the digest is a checksum of the file's contents. If anything in the file changes, the checksum no longer matches, and Docker refuses to use it.

### When to update the pin

Update when **any** of these is true:

- A new upstream security advisory affects the version you're pinned to. "Upstream" means the original project, in this case `sooperset/mcp-atlassian`.
- You need a bug fix, or support for an Atlassian API change, that only exists in a newer release.
- Your organisation requires a higher minimum version than the one this repo pins.

**Don't** update casually just to have the newest version, and never switch to `:latest`.

### How to update safely

1. **Do your homework.** Read the [mcp-atlassian releases](https://github.com/sooperset/mcp-atlassian/releases) and the security advisories for the version you're considering. Confirm it's at least 0.22.0, and ideally that it includes everything fixed in 0.24.8, unless you have a strong reason otherwise.

2. **Download by tag and record the digest Docker actually received.** On a machine with Docker:

   ```bash
   docker pull ghcr.io/sooperset/mcp-atlassian:NEW_VERSION
   docker image inspect "ghcr.io/sooperset/mcp-atlassian:NEW_VERSION" --format '{{index .RepoDigests 0}}'
   ```

   Replace `NEW_VERSION` with the real version, for example `0.25.0`. The second command prints something like:

   ```
   ghcr.io/sooperset/mcp-atlassian@sha256:1234abcd...
   ```

   Build the new pinned name by combining the tag and the digest: `ghcr.io/sooperset/mcp-atlassian:NEW_VERSION@sha256:1234abcd...`. Do this pull from a network and account you trust. Never copy a digest from an untrusted chat message or an unofficial **mirror** (a copy of the registry hosted by someone else).

3. **Replace the old pinned name everywhere it appears in this repo:**
   - `templates/docker-mcp/jira-mcp-atlassian.yaml` (primary)
   - `scripts/macos/setup.sh`, `scripts/smoke-verify.sh`
   - `scripts/windows/setup.ps1`, `scripts/windows/smoke-verify.ps1`
   - `README.md` and `docs/guide.md` (this section, plus the "What you get" and troubleshooting tables)

   A quick way to find every occurrence:

   ```bash
   grep -rn "mcp-atlassian:0.24.8" .
   ```

4. **Run setup again from the repo root.** This reinstalls the updated server YAML, refreshes the Docker MCP profiles from it, and re-merges your agent configs. As usual, setup makes a timestamped backup before merging.

5. **Test it.** Run the smoke script (`./scripts/smoke-verify.sh` or `.\scripts\windows\smoke-verify.ps1`). Then restart each configured AI app and check that the read-only tools still work, and the write tools too if you installed them. Test against a **low-risk ticket**, such as a test issue nobody depends on.

6. **Commit the pin change on its own.** Make it a separate git commit with no other changes, so that if the new image misbehaves you can undo it cleanly with `git revert`.

7. **Bump the toolkit version and ship a release.** After the pin is committed, bump SemVer in `VERSION` (usually a **patch**), update `CHANGELOG.md`, and publish a GitHub Release so other users can install a tag that freezes the new digest. See [Releasing](releasing.md).

If you only want to **try out** a version temporarily, you can set the `MCP_ATLASSIAN_IMAGE` environment variable when running setup. Setup uses it for `docker pull` and as the smoke-check default. For example:

```bash
MCP_ATLASSIAN_IMAGE="ghcr.io/sooperset/mcp-atlassian:NEW_VERSION@sha256:1234abcd..." ./scripts/macos/setup.sh
```

However, the gateway itself always uses the **authoritative pin**: the `image:` field in `templates/docker-mcp/jira-mcp-atlassian.yaml`. Put the digest-pinned value there before treating a version as the new default.

---

## Development panel and scoped tokens

`jira-readonly` allowlists `jira_get_issue_development_info` and `jira_get_issues_development_info`. Those tools call Jira's undocumented Development panel API (`/rest/dev-status/…`).

With this toolkit's default **scoped** token + Atlassian gateway URL (`api.atlassian.com/ex/jira/<cloudId>`), that endpoint may return **401 Unauthorized** (or an empty PR/branch list) even when `jira_search` / `jira_get_issue` work and the ticket shows linked GitHub PRs in the UI. `jira_search_fields` and `jira_get_project_versions` use ordinary Jira REST and are unaffected.

If you need Development panel data and hit 401, that is an upstream auth/API limitation for scoped tokens on the plugin endpoint — not a missing tool on the allowlist. Omit `application_type` when calling (auto-discover); passing `GitHub` can skip discovery and return empty or error for "GitHub for Jira" Cloud apps.

---

## Deliberately not covered

This tool intentionally does **not** handle:

- **Editing other application repositories.** It only touches your AI apps' config files and the Docker MCP state on your machine (secrets, profiles and the installed server YAML).
- **Hosted Atlassian Rovo or OAuth allowlisting.** Rovo is Atlassian's own cloud-hosted AI and MCP offering. **OAuth** is the "log in with…" style of authorisation, where an app gets access without seeing your password. This repo runs the server locally and uses an API token instead.
- **Writing custom Kontext policy files.** Kontext rules are written in **YAML**, a human-readable configuration format. This guide only covers moving from Observe mode to Enforce mode.
- **Other ways of connecting or logging in to Jira.** Version 1 supports exactly one method: a scoped API token with your email (Basic auth), sent to the Atlassian gateway URL built from your site's Cloud ID.
- **Publishing a private OCI MCP catalog.** An **OCI** catalog would be a shared list of MCP servers published to a container registry. ("OCI" is the Open Container Initiative, the standard format Docker images use.) This repo doesn't do that. Instead, each workstation installs the profiles and server YAML straight from this repo.
