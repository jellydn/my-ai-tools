---
title: "Pi Roam"
type: entity
tags: [tool, server, pi, alpha]
updated: 2027-01-02
---

# Pi Roam

Self-hosted server for [[entities/pi-agent|Pi]] ([pi.dev/roam](https://pi.dev/roam)): a browser UI for Pi sessions, plugins, and optional remote access. Alpha as of 2027-01-02 (`@earendil-works/pi-roam` 1.12.0). Binary: `pi-roam`, installed by `curl -fsSL https://pi.dev/roam/install.sh | sh`.

## Configuration

Roam reads `~/.config/pi/`, never `~/.pi/`. On Linux, an absolute `XDG_CONFIG_HOME` moves only `server/` and the family `plugins/`; agent files stay in `~/.config/pi/`:

- `AGENTS.md`, `mcp.json`, `skills/`, `prompts/` — agent files for every Pi on the machine
- `plugins/` — plugins every Pi loads
- `server/<name>/` — one server's `pi.json`, `plugins/`, `mcp.json`, `models.json`

## In my-ai-tools

- Opt-in install: `./cli.sh --with-tools=pi-roam` (off the `-y` allowlist while alpha). Installer: `lib/install-pi-roam.sh`.
- One source with Pi: `AGENTS.md` and `mcp.json` install from `configs/pi/`. `configs/pi-roam/` holds only Roam-only content (`prompts/`, the README, and `plannotator-inbox/`, the `jellydn.inbox` plugin that gives agents the Plannotator Inbox tools).
- `~/.config/pi/skills` links to `~/.agents/skills` like other tools.
- Prompts install with a `.bak` of a same-named local prompt.
- `generate.sh` exports only `prompts/` and warns on drift in `AGENTS.md` and `mcp.json`.
- Plugins install on the running server: `pi-roam plugin install <npm:|git:|folder>`.
- Remote access: Radius (`pi-roam login --radius`) or your own tunnel (`pi-roam restart --public-host <name>`; a running server refuses a plain `--public-host`; under a service manager, put the flag in its `pi-roam server` command). Always-on: run `pi-roam server` under launchd or systemd.

## Related

- [[entities/pi-agent]] — Pi CLI, which keeps its files in `~/.pi/agent/`
- [[entities/my-ai-tools-repo]] — Monorepo structure
