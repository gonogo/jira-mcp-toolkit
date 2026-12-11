# Releasing jira-mcp-toolkit

This repo uses [Semantic Versioning](https://semver.org/) for the toolkit itself. Colleagues should install from a **git tag** / GitHub Release, not from floating `main`.

The digest-pinned `mcp-atlassian` image is a **dependency of the release**, not a second product users version separately. Bumping that pin usually means a toolkit **patch** release.

## SemVer for this repo

- **MAJOR** — breaking install contract (renamed profiles/agent keys, secret name, auth method, or anything that invalidates a greenfield install from an older tag).
- **MINOR** — new capabilities that remain compatible for a fresh install from the previous tag.
- **PATCH** — fixes, docs, and most upstream image digest bumps that keep the same tools/auth story.

## Steps

1. Bump the single-line version in [`VERSION`](../VERSION) (for example `1.0.0` → `1.0.1`).
2. Move notes from `## [Unreleased]` into a new dated section in [`CHANGELOG.md`](../CHANGELOG.md), and refresh the compare links at the bottom.
3. If you changed the Docker image pin, follow [Why this exact Docker image](guide.md#why-this-exact-docker-image) first, then include the new pin string in the CHANGELOG entry.
4. Commit on `main` (version bump + changelog + any code/docs for that release).
5. Tag and publish:

```bash
git tag -a vX.Y.Z -m "vX.Y.Z"
git push origin vX.Y.Z
gh release create vX.Y.Z --title "vX.Y.Z" --notes-file - <<'EOF'
Paste the CHANGELOG section for this version here.

Pinned image:
ghcr.io/sooperset/mcp-atlassian:…@sha256:…
EOF
```

Do not attach binaries. The release **is** the tagged tree (scripts and templates).

## After an image pin change

1. Update the pin everywhere (see the image bump procedure in the guide).
2. Bump toolkit SemVer (usually **patch**).
3. Ship a GitHub Release so other users get a pinable tag with the new digest frozen in.
