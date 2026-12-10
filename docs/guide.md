# Hardened Jira MCP: a plain-English guide

## What this is, in one paragraph

This repo sets up a way for AI coding assistants (Cursor, Claude Code and VS Code) to read your Jira tickets, and optionally change them. It does this through an **MCP server**. MCP stands for **Model Context Protocol**. It's an open standard that lets an AI assistant call outside "tools", such as "search Jira" or "open issue SUB-123", in a consistent way. An **MCP server** is the small program that provides those tools. The AI app, called the **MCP client**, starts the server and talks to it.

"Hardened" means the setup is deliberately locked down in three ways:

1. **Your scoped Atlassian API token never sits in a plain-text config file.** It's kept in your operating system's built-in password vault, called the **OS key store**. On macOS that's **Keychain**. On Windows it's **Credential Manager**. A **scoped API token** is a long secret string limited to permissions you choose; anyone who has it can act as you in Jira within those scopes.
2. **The MCP server runs inside a Docker container with very few permissions.** **Docker** runs programs in isolated "boxes" called **containers**. A container is built from an **image**, which is a packaged snapshot of the program and everything it needs. Here the container gets a read-only filesystem and no extra Linux privileges.
3. **Only a short list of tools is switched on.** This is called an **allowlist**: everything is blocked unless it's explicitly allowed. By default the assistant can only search and read issues. It can't change them.

It's **local**. Everything runs on your own computer rather than through a hosted service in the cloud.

---

## What you get

| Piece | What it does |
|---|---|
| `jira-readonly` (default) | An MCP server entry that can only search for issues and open them. It can't change anything. |
| `jira` (you choose to add it) | A second MCP server entry that can also create and update issues, add comments, and **transition** issues. Transitioning means moving an issue through its workflow, for example from "To Do" to "In Progress". |
| OS key store | Stores your token under the name `jira-mcp-token`. The token is never written into config files. |
| Docker | Runs the Atlassian MCP server image `ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b` with a read-only filesystem and no extra capabilities. The long name is explained later in this guide. |
| Kontext (recommended) | An optional security layer that watches what the AI assistant tries to do. It can start by just observing and later block risky actions. |

The two `jira-*` entries are called **profiles**: two versions of the same server with different tool allowlists.

During setup you'll be asked for your Jira **site URL** (the address in your browser) and a **project filter**. Setup looks up your site's **Cloud ID** and writes the **gateway** URL that scoped tokens require into each agent config. The project filter limits the assistant to certain Jira projects. Each project has a short **project key**, which is the prefix on its ticket numbers, so `SUB` is the key in `SUB-123`. The templates ship with these defaults:

- Site (browser): `https://eaflood.atlassian.net`
- API URL stored as `JIRA_URL`: `https://api.atlassian.com/ex/jira/<cloudId>`
- Projects filter: `SUB`

If your Jira site or projects are different, enter your own values when setup asks.

---

## Scoped API tokens

This toolkit assumes a **scoped** Atlassian API token (also called an API token **with scopes**). A scoped token is limited to the permissions you pick when you create it. Scoped tokens only work against Atlassian's API **gateway**, not against your normal browser site URL:

| Kind of URL | Example | Use with scoped token? |
|---|---|---|
| Site (browser) | `https://eaflood.atlassian.net` | No — typically `401 Unauthorized` |
| Gateway (API) | `https://api.atlassian.com/ex/jira/<cloudId>` | Yes |

Setup asks for the site URL, fetches `https://<site>/_edge/tenant_info` to read `cloudId`, and stores the gateway URL as `JIRA_URL`. You can also open that `tenant_info` page in a browser and copy the UUID yourself if lookup fails.

### How to create the token

1. Open [id.atlassian.com → Security → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens).
2. Choose **Create API token with scopes** (not the plain "Create API token" without scopes).
3. Name it something you'll recognise (for example `hardened-jira-mcp-readonly`).
4. Set a **short expiry** if your organisation allows it (days to months, not years).
5. Select app **Jira**.
6. Add the **classic** scopes below (prefer classic over long lists of granular scopes — one classic scope covers the REST calls these tools need).
7. Create the token, copy it once, and paste it when setup (or `store-token`) asks. Store it only in the OS key store; never in `mcp.json` or chat.

Official overview: [Manage API tokens for your Atlassian account](https://support.atlassian.com/atlassian-account/docs/manage-api-tokens-for-your-atlassian-account/).

### Which scopes to set

Use **classic** scopes:

| Profile you install | Classic scopes | What they allow |
|---|---|---|
| `jira-readonly` (default) | `read:jira-work`, `read:jira-user` | Search/get issues; `read:jira-user` is required for `/myself` auth checks (setup + MCP) |
| `jira` (writes) or **both** | `read:jira-work`, `write:jira-work`, `read:jira-user` | Above, plus create/update issues, comments, and transitions |

Do **not** add delete or admin scopes. This repo's allowlist never exposes delete tools, and a narrower token still limits damage if the token leaks.

If you later add the write profile, create a new token with the write scopes (or update your mental checklist and replace the stored token), then run setup again and choose to replace the key-store entry.

Auth is still **email + token** (HTTP Basic). You do not need OAuth for this toolkit.

---

## Before you start

1. **Install Docker Desktop and start it.** Docker Desktop is the app that runs Docker on macOS and Windows. You can check it's running from a terminal:

   ```bash
   docker info
   ```

   If this prints a lot of system information, Docker is running. If it prints an error such as "Cannot connect to the Docker daemon", start Docker Desktop first. The **daemon** is the background service that does Docker's work.

2. **Create a scoped Atlassian API token** for your account email (see [Scoped API tokens](#scoped-api-tokens) above).

3. **Have your Jira site URL and email to hand.** The site URL is the address you see in your browser when using Jira, such as `https://yourcompany.atlassian.net`. Setup turns that into the gateway URL automatically.

You **don't** need to change any other project repositories. This is a standalone personal tool. It only changes the settings of the AI apps on your machine.

---

## Install on macOS

Open a terminal, go to the **repo root** (the top-level folder you cloned this repo into), and run the setup script:

```bash
cd ~/path/to/hardened-jira-mcp
./scripts/macos/setup.sh
```

Setup is an interactive terminal wizard with numbered steps. Where a value appears in **[brackets]**, press **Enter** to keep that default; type a new value only if you need to override it. Email has no default and must be typed. Profile uses a numbered menu; agents use a checklist you toggle by number (Enter confirms).

The script will:

1. **Pull the pinned Docker image.** "Pull" means download it. "Pinned" means it always uses one exact version (see below).
2. **Ask for your site URL, email and project filter.** It looks up your Cloud ID and sets `JIRA_URL` to the scoped-token gateway. Site URL and project filter have defaults; email does not.
3. **Ask which profile to install:** **readonly**, **writes**, or **both**. Enter keeps readonly. The next step shows the scopes that profile needs.
4. **Save your scoped token in Keychain** as `jira-mcp-token`, or keep the one that's already there. You type the token at a hidden prompt. Setup then **calls Jira `/myself`** with that token against the gateway URL and will not continue until auth succeeds.
5. **Ask which AI apps to configure:** **cursor**, **claude**, **vscode**, or any combination via the checklist. Enter keeps cursor only.
6. **Make a backup of each selected config file, then merge in the Jira entries.** If only one of `jira` / `jira-readonly` is being installed and the other already exists, setup **syncs shared env** (gateway URL, email, projects filter, image) onto that sibling so the two cannot drift.
7. **Offer to install Kontext.** This is recommended but not required. Enter accepts the recommended Yes.

When finished it prints a short summary of what was configured.

When it's done, **fully quit and reopen** each AI app you configured. They only read their MCP settings when they start.

---

## Install on Windows

Open **PowerShell** (Windows' built-in command shell), go to the repo root, and run:

```powershell
cd C:\path\to\hardened-jira-mcp
.\scripts\windows\setup.ps1
```

The steps and wizard UX are the same as on macOS (including Cloud ID lookup and scoped-token guidance). The token goes into **Windows Credential Manager** under the name `jira-mcp-token`, and Docker Desktop runs the container.

**Python 3** must be installed. The script uses it only to edit the JSON config files safely. JSON is the text format these config files use, and editing it with a proper parser avoids breaking the file with a misplaced comma or bracket. If you get a script-execution error, your PowerShell **execution policy** (a Windows setting that controls whether scripts may run) may be blocking it. Check your organisation's guidance before changing it.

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
- **`stdio`** stands for "standard input/output". It means the AI app starts the MCP server as a local program and talks to it through that program's input and output streams, rather than over a network connection. VS Code needs this stated explicitly.

To give you a feel for it, a Cursor entry looks roughly like this. The exact contents come from the templates in `templates/`:

```json
{
  "mcpServers": {
    "jira-readonly": {
      "command": "/path/to/hardened-jira-mcp/scripts/macos/run-jira-mcp.sh",
      "env": {
        "MCP_ATLASSIAN_IMAGE": "ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:...",
        "JIRA_URL": "https://api.atlassian.com/ex/jira/YOUR_CLOUD_ID"
      }
    }
  }
}
```

There's **no token** in there. The run script fetches the token from the key store each time the server starts. `JIRA_URL` must be the **gateway** form above when using a scoped token — not `https://eaflood.atlassian.net`.

Some setup work happens **only once**, whichever apps you pick: pulling the Docker image, storing the token, offering Kontext, and choosing the profile. The **backup and merge** step happens **once for each app you pick**. Any other MCP servers already in those files are left untouched.

---

## Start read-only, add writes only if you need them

Start with **`jira-readonly`**. It covers everyday questions like "find the ticket about the login bug" or "what does SUB-123 say?".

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
- **Shell commands that try to dig out secrets.** For example, printing **environment variables** (settings passed to a program when it starts, sometimes containing secrets), inspecting Docker internals, or reading from the OS key store.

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
- **The first time you use it on macOS,** Keychain will show a pop-up asking whether your AI app may read `jira-mcp-token`. Click **Always Allow**. Otherwise you'll be asked every time the server starts.
- **The token is handed to the container only while it's running.** The run script reads it from the key store and passes it in at startup. It's never saved in `mcp.json`.

---

## Troubleshooting

| Symptom | What to check |
|---|---|
| The assistant has no Jira tools | Fully quit and restart the AI app. Then open its config file (see the table above) and check that the profile you expected is there. |
| `401 Unauthorized` / auth failures with a fresh token | Almost always a **scoped token + wrong URL**. `JIRA_URL` must be `https://api.atlassian.com/ex/jira/<cloudId>`, not `https://….atlassian.net`. Re-run setup so it resolves the Cloud ID and passes the `/myself` check, or fix `JIRA_URL` in the agent config and restart the app. Also confirm you created **Create API token with scopes** (not an unscoped token) and included the scopes for your profile. |
| `Unauthorized; scope does not match` | Token is valid but missing a scope for that call. For setup/`/myself` include classic `read:jira-user` as well as `read:jira-work`. Recreate the token, **replace** the Keychain/Credential Manager entry (a one-off curl does not update the store), re-run setup. |
| `outside the configured JIRA_PROJECTS_FILTER or could not be verified` | Often a **disguised auth failure** (401), not a wrong projects filter. Confirm both `jira` and `jira-readonly` use the same gateway `JIRA_URL`, re-run setup so the credential check passes, then restart the agent. |
| `jira` and `jira-readonly` disagree on `JIRA_URL` | One profile was updated without the other. Re-run setup (sibling sync fixes shared env) or align both to `https://api.atlassian.com/ex/jira/<cloudId>`. |
| Empty results or permission errors on search/get | The token may be missing `read:jira-work`, or your Atlassian user lacks Browse Projects on that project. Check scopes and the projects filter. |
| "no Keychain item" or a missing-credential error | The token isn't in the key store. From the repo root, run `./scripts/macos/store-token.sh` (macOS) or `.\scripts\windows\store-token.ps1` (Windows), or just run setup again. |
| Cloud ID lookup failed during setup | Open `https://<your-site>.atlassian.net/_edge/tenant_info` in a browser, copy the `cloudId` UUID, and paste it when setup asks. |
| Docker errors | Is Docker Desktop running? Has the image been downloaded? You can download it manually with `docker pull ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b` |
| You want to undo a merge | Next to each config file there's a backup named like `mcp.json.bak.<timestamp>`. Copy it back over the config file, for example `cp ~/.cursor/mcp.json.bak.20261210-164800 ~/.cursor/mcp.json` |
| `kontext doctor` reports problems | Run `kontext setup` again. On macOS, after upgrading Kontext, try `kontext doctor --fix`. |
| You find a token written in a config file | That shouldn't happen and counts as a bug. Delete it from the file (or restore a clean backup), store the token only in the OS key store, and consider **revoking** the token (cancelling it in your Atlassian settings) and making a new one, since it was exposed. |

---

## Quick checks after installing

These are **smoke checks**: quick, basic tests to confirm nothing is obviously broken.

1. **Open each configured app's MCP config file** and confirm the API token does **not** appear anywhere in plain text.
2. **Check the image is present** with the right version:

   ```bash
   docker images ghcr.io/sooperset/mcp-atlassian
   ```

   You should see a row with the tag `0.24.8`.
3. **In the AI app, look at the tools listed for each Jira server.** Only the allowlisted tools should appear. `jira-readonly` should show only search and read tools.
4. **If you installed Kontext,** run `kontext doctor` and confirm it reports healthy.

The repo also includes a script that automates some of these checks: `./scripts/smoke-verify.sh` on macOS, or `.\scripts\windows\smoke-verify.ps1` on Windows.

---

## Why this exact Docker image

This repo does **not** use the `:latest` tag. On Docker, `:latest` simply means "whatever the publisher most recently uploaded", so what you get can change without warning. Instead, the repo pins both a specific release **and** the image's content fingerprint:

`ghcr.io/sooperset/mcp-atlassian:0.24.8@sha256:a62b1725c31ef2ac50074eb8b1dac88f9167fa56901b2dfa0a45414225e3431b`

Here's that name broken into parts:

- `ghcr.io`: the **registry**, the server the image is downloaded from. This one is GitHub Container Registry.
- `sooperset/mcp-atlassian`: the publisher's account and the image name.
- `:0.24.8`: the **tag**, a human-friendly version label.
- `@sha256:a62b…`: the **digest**, a unique fingerprint calculated from the image's exact contents.

### Why `sooperset/mcp-atlassian`

This is the open-source Atlassian MCP server that this toolkit wraps. Running it yourself, rather than using a hosted MCP service, has three advantages:

- **Your API token stays on your machine.**
- **You can allowlist tools** through the `ENABLED_TOOLS` setting, so the assistant only sees the tools you approve.
- **Docker can strip away privileges** using these options:
  - `--read-only`: the container can't write to its own filesystem, so an attacker who got in couldn't easily install anything or change files.
  - `--cap-drop=ALL`: removes every Linux **capability**. Capabilities are fine-grained special permissions, such as changing network settings.
  - `no-new-privileges`: stops processes inside the container from gaining more permissions later, for example through programs designed to run with elevated rights.

### Why version `0.24.8`

`0.24.8` was chosen as a known-good release with important **security** fixes:

- **Never go below 0.22.0.** Earlier versions had an **SSRF** flaw. SSRF stands for **Server-Side Request Forgery**: an attacker tricks a server into making web requests on their behalf, which can reach internal systems the attacker couldn't reach directly. Here it came from not checking the `icon_url` value properly. The flaw is tracked as [CVE-2026-77245](https://www.cve.org/CVERecord?id=CVE-2026-77245) and [GHSA-6rrj-86cw-gg9j](https://github.com/sooperset/mcp-atlassian/security/advisories/GHSA-6rrj-86cw-gg9j). A **CVE** is a standard public ID for a known vulnerability. A **GHSA** is GitHub's own security advisory ID for the same kind of thing.
- **Prefer 0.24.8 or newer.** The [v0.24.8 release](https://github.com/sooperset/mcp-atlassian/releases/tag/v0.24.8) also fixes several later advisories. These cover how Markdown and Atlassian's storage format are handled, checks on proxy paths, ways the project filter could be bypassed, how sessions are tied to connections, and related issues.

Don't move to a newer version just because one exists. Treat every upgrade as a deliberate change made for a security or compatibility reason.

### Why the `@sha256:…` digest

A tag like `0.24.8` is only a label. The publisher, or someone who has compromised their account, can point it at different contents later. The digest is calculated from the image's actual bytes, so it can't be moved. Pinning the digest means every install gets exactly the same container contents that were checked when this repo was set up, until you change the pin on purpose.

As an analogy, the tag is like a file called `report-final.docx`, while the digest is a checksum of the file's contents. If anything in the file changes, the checksum no longer matches and Docker refuses to use it.

### When to update the pin

Update when **any** of these is true:

- A new upstream security advisory affects the version you're pinned to. "Upstream" means the original project, in this case `sooperset/mcp-atlassian`.
- You need a bug fix, or support for an Atlassian API change, that only exists in a newer release.
- Your organisation requires a higher minimum version than the one this repo pins.

**Don't** update casually just to have the newest version, and never switch the scripts to `:latest`.

### How to update safely

1. **Do your homework.** Read the [mcp-atlassian releases](https://github.com/sooperset/mcp-atlassian/releases) and security advisories for the version you're considering. Confirm it's at least 0.22.0, and ideally includes everything fixed in 0.24.8, unless you have a strong reason otherwise.

2. **Download by tag and record the digest Docker actually got.** On a machine with Docker:

   ```bash
   docker pull ghcr.io/sooperset/mcp-atlassian:NEW_VERSION
   docker image inspect "ghcr.io/sooperset/mcp-atlassian:NEW_VERSION" --format '{{index .RepoDigests 0}}'
   ```

   Replace `NEW_VERSION` with the real version, for example `0.25.0`. The second command prints something like:

   ```
   ghcr.io/sooperset/mcp-atlassian@sha256:1234abcd...
   ```

   Build the new pinned name by combining the tag and digest: `ghcr.io/sooperset/mcp-atlassian:NEW_VERSION@sha256:1234abcd...`. Do this pull from a network and account you trust. Never copy a digest from an untrusted chat message or an unofficial **mirror** (a copy of the registry hosted by someone else).

3. **Replace the old pinned name everywhere it appears in this repo:**
   - `scripts/macos/setup.sh`, `scripts/macos/run-jira-mcp.sh`, `scripts/smoke-verify.sh`
   - `scripts/windows/setup.ps1`, `scripts/windows/run-jira-mcp.ps1`, `scripts/windows/smoke-verify.ps1`
   - `templates/macos/*.json`, `templates/windows/*.json`
   - `README.md` and `docs/guide.md` (this section, plus the "What you get" and troubleshooting tables)

   A quick way to find every occurrence:

   ```bash
   grep -rn "mcp-atlassian:0.24.8" .
   ```

4. **Run setup again from the repo root.** This updates each AI app's config with the new `MCP_ATLASSIAN_IMAGE` value. Setup makes a timestamped backup before merging, as usual.

5. **Test it.** Run the smoke script (`./scripts/smoke-verify.sh` or `.\scripts\windows\smoke-verify.ps1`). Then restart each configured AI app and check that the read-only tools still work, and the write tools if you installed them. Test against a **low-risk ticket**, such as a test issue nobody depends on.

6. **Commit the pin change on its own.** Make it a separate git commit with no other changes, so that if the new image misbehaves you can undo it cleanly with `git revert`.

If you only want to **try out** a version temporarily, you can set `MCP_ATLASSIAN_IMAGE` as an environment variable when running the setup or run scripts:

```bash
MCP_ATLASSIAN_IMAGE="ghcr.io/sooperset/mcp-atlassian:NEW_VERSION@sha256:..." ./scripts/macos/setup.sh
```

Before treating it as the new default, though, put the digest-pinned value into the repo files as described above.

---

## Deliberately not covered

This tool intentionally does **not** handle:

- **Editing other application repositories.** It only touches your AI apps' config files.
- **Hosted Atlassian Rovo or OAuth allowlisting.** Rovo is Atlassian's own cloud-hosted AI and MCP offering. **OAuth** is the "log in with…" style of authorisation, where an app gets access without seeing your password. This repo runs the server locally and uses an API token instead.
- **Writing custom Kontext policy files.** Kontext rules are written in **YAML**, a human-readable configuration format. This guide only covers moving from Observe to Enforce.
- **Other ways of connecting or logging in to Jira.** Version 1 supports exactly one method: scoped API token with email (Basic auth) against the Atlassian gateway URL derived from your site.
