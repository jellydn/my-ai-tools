---
name: openmausbot-setup
description: "Install OpenMausBot from source on a Mac at a pinned commit, with its justfile and mise-pinned Node, plus optional launchd agents so it starts at login."
version: 1.0.0
author: my-ai-tools
license: MIT
compatibility: cline, claude, opencode, amp, codex, gemini, cursor, pi
hint: Use when the user wants OpenMausBot set up on another Mac the same way it runs on acx-mac, or wants it to start at login.
user-invocable: true
metadata:
  audience: all
  workflow: setup
  related_skills: [tmux, mac-disk-cleanup]
---

# OpenMausBot Setup

Install [OpenMausBot](https://github.com/milind-soni/OpenMausBot) from source on a Mac, the way acx-mac runs it: the harness (`pnpm dev:server`) on `127.0.0.1:8799`, the Vite web app (`pnpm dev`) on `127.0.0.1:5199`, and a named Cloudflare tunnel that serves the web app on a public hostname.

`scripts/setup.sh` does the repeatable part. The steps in "Manual steps" stay manual because they need secrets or a sign-in that differ on each Mac.

## Rules

- **Install only.** Do not copy the bot data folder (`~/.openmausbot`). Each Mac keeps its own data. It also holds absolute paths of the Mac it came from.
- **Never put secrets in Git.** Tunnel credentials, `.env.local` values, and CLI logins stay on the Mac. The skill ships `files/env.local.example` with placeholders only.
- **Do not touch a bot that already runs.** Run setup in a new `--dir`, or stop the bot first (`just down`). With `--launchd`, the script checks the harness, webhook, and web app ports first and stops before it changes anything if another process uses one. Two cases pass the check: `--no-load` skips it, because it starts nothing, and a port held by this install's own loaded agents passes, because setup replaces them. With `--dry-run`, the check runs too, but it only warns about a busy port.
- Run every command on the target Mac itself.

## What setup.sh does

1. Clones `milind-soni/OpenMausBot` (blobless) and checks out commit `36f373d31a` on a branch named `openmausbot-local`.
2. Applies `files/pnpm-workspace.patch`. It adds `core-js` and `workerd` to `allowBuilds` in `pnpm-workspace.yaml`, so pnpm runs their install scripts and prints no "Ignored build scripts" warning. `workerd` needs its script to fetch the binary that `wrangler` uses for `cloudflare/control-plane`; the `core-js` script only prints a notice.
3. Adds `justfile`, `mise.toml` (Node 26.15.1, pnpm 10.33.0), and `docs/local-vm-runtimes.md`, and lists them in `.git/info/exclude`. Then `git status` shows only the patch.
4. Writes `.env.local` (mode 600) from `files/env.local.example` with the ports, public URL, and tunnel name.
5. Runs `mise install` and `pnpm install --frozen-lockfile`. Expect about 3 GB in `node_modules`.
6. With `--launchd`, writes three launchd agents (server, app, tunnel) to `.just/launchd/`, copies them to `~/Library/LaunchAgents`, and loads them.

The script is safe to run again. It keeps an existing checkout at the same commit, skips the patch when it is already applied, and changes in `.env.local` only the keys you pass as options.

## Step 1: Prerequisites

```bash
brew install git mise just cloudflared
```

Docker Desktop or OrbStack is optional. OpenMausBot needs it only for the Local VM desktop. Kiri does not work for that; `docs/local-vm-runtimes.md` gives the reasons.

## Step 2: Run setup

Copy this skill to the Mac (or clone my-ai-tools there), then run:

```bash
bash skills/openmausbot-setup/scripts/setup.sh --dry-run \
  --dir ~/src/OpenMausBot --public-url https://bot.example.com --tunnel bot
bash skills/openmausbot-setup/scripts/setup.sh \
  --dir ~/src/OpenMausBot --public-url https://bot.example.com --tunnel bot
```

| Option           | Default             | Sets                                                                        |
| ---------------- | ------------------- | --------------------------------------------------------------------------- |
| `--dir`          | `~/src/OpenMausBot` | Install folder                                                              |
| `--commit`       | `36f373d31a86…`     | Commit to check out. The patch is made for this commit.                     |
| `--server-port`  | `8799`              | `OMB_PORT` (harness)                                                        |
| `--app-port`     | `5199`              | `OMB_UI_PORT` (Vite; the tunnel points here)                                |
| `--public-url`   | empty               | `OMB_PUBLIC_URL` (origin of pairing links; Vite also allows its host)       |
| `--tunnel`       | empty               | `OMB_TUNNEL_NAME` (Cloudflare tunnel for `just tunnel`)                     |
| `--launchd`      | off                 | Start the bot at login. Add `--no-load` to only write and check the plists. |
| `--label-prefix` | `dev.openmausbot`   | launchd labels, such as `dev.openmausbot.server`                            |
| `--skip-install` | off                 | Skip `mise install` and `pnpm install`                                      |

Without `--public-url` and `--tunnel`, the bot runs on this Mac only.

The harness also listens for webhooks on the next port (`--server-port` + 1, so 8800 by default). To run a second bot on the same Mac, pick ports that leave both free, set its own `OMB_DATA_DIR` in `.env.local` (otherwise both bots share `~/.openmausbot`), and pass another `--label-prefix` with `--launchd` (otherwise the second install replaces the first one's agents).

## Step 3: Manual steps

Do these before you start the bot.

**Tunnel credentials.** Choose one:

- **New tunnel for this Mac (recommended).** Each Mac gets its own hostname:

  ```bash
  cloudflared tunnel login                         # writes ~/.cloudflared/cert.pem
  cloudflared tunnel create bot2                   # writes ~/.cloudflared/<tunnel-id>.json
  cloudflared tunnel route dns bot2 bot2.example.com
  ```

  Then pass `--tunnel bot2 --public-url https://bot2.example.com` to setup.

- **Move the existing tunnel.** Copy `~/.cloudflared/cert.pem` and `~/.cloudflared/<tunnel-id>.json` from the old Mac over a private channel (AirDrop or `scp`), then `chmod 600` them. **Stop the tunnel on the old Mac first.** When two Macs run the same tunnel, Cloudflare sends requests to both, and each Mac has a different bot.

The tunnel needs no `config.yml`. `just tunnel` runs `cloudflared tunnel run --url http://127.0.0.1:<app-port> <name>`.

**.env.local values.** Open `<dir>/.env.local` and check the ports, `OMB_PUBLIC_URL`, and `OMB_TUNNEL_NAME`. Add any optional secrets you use, such as `OMB_LICENSE_KEY`. The harness reads `.env.local` only through the justfile, at start. The `.env.example` in the OpenMausBot checkout is for Docker Compose and does not apply here.

**AI CLI sign-in.** The bot runs the coding CLIs installed on the Mac, with their own logins. Install and sign in to the ones you use. acx-mac uses the OpenCode and Command Code engines. Its bot data also has Claude and Codex files.

```bash
claude            # then /login
codex login
opencode auth login
```

Sign in to Command Code with its own login command. After the first start, set the provider keys and connections (for example DeepSeek and Composio) again in the web app. They live in the bot data folder, which setup does not copy.

## Step 4: Start

By hand:

```bash
cd ~/src/OpenMausBot
just serve      # harness and web app in the background, logs in .just/
just tunnel     # in another terminal, or `just up` for both
just down       # stop the harness, the web app, and a tunnel started by just tunnel or just up
```

At login: run setup again with `--launchd`. Do not also run `just serve`, because both use the same ports. `just down` does not stop the agents. Run setup with `--launchd` again after you change `.env.local`, with the same `--dir` and `--label-prefix` as the first run (the defaults select the default install): it restarts the agents, and it removes the tunnel agent when `OMB_TUNNEL_NAME` is empty. If you change `--label-prefix`, remove the agents with the old prefix first. To stop or remove the agents:

```bash
prefix=dev.openmausbot   # or the --label-prefix of this install
launchctl bootout gui/$(id -u)/$prefix.server   # also .app and .tunnel
rm ~/Library/LaunchAgents/$prefix.*.plist
```

## Step 5: Verify

```bash
curl -sf http://127.0.0.1:8799/api/health && echo harness ok
curl -sf -o /dev/null http://127.0.0.1:5199/ && echo web app ok
curl -sI https://bot.example.com | head -1        # through the tunnel
```

Open `http://127.0.0.1:5199/` and finish onboarding. Then pair devices through the public URL.

## Troubleshooting

| Symptom                                                   | Cause and fix                                                                                                                             |
| --------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| Vite answers `Blocked request. This host is not allowed.` | `OMB_PUBLIC_URL` is empty or has another host. Set it in `.env.local` and restart the web app.                                            |
| Pairing links show `127.0.0.1`                            | The harness started before `OMB_PUBLIC_URL` was set. It reads it only at start. Run `just down` and `just serve`.                         |
| Requests through the tunnel fail the same-origin check    | Something rewrites the `Host` header. Keep `cloudflared tunnel run --url …` without `--http-host-header`.                                 |
| `port … is in use` from setup                             | A bot already runs. Stop it, or pass other `--server-port` and `--app-port`.                                                              |
| `patch does not apply`                                    | `--commit` is not `36f373d31a`. Use the default commit, or update `files/pnpm-workspace.patch` for the new commit.                        |
| launchd agent restarts in a loop                          | Read `<dir>/.just/<name>.log`. A missing `node` or `pnpm` means the mise shims are not in `~/.local/share/mise/shims`; run `mise reshim`. |
