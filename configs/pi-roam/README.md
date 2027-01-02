# Pi Roam configs

[Pi Roam](https://pi.dev/roam) ([source](https://github.com/earendil-works/pi/tree/main/apps/roam), [docs](https://docs.earendil.com/pi/latest/roam)) is Pi's self-hosted server: a browser UI for Pi sessions, plugins, and optional remote access. It is **alpha**, so the installer keeps it off the `-y` defaults. Opt in:

```bash
./cli.sh --with-tools=pi-roam          # or: install.sh --with-tools=pi-roam
```

The installer runs the upstream script (`curl -fsSL https://pi.dev/roam/install.sh | sh -s -- --yes`). That script installs the server only, with its own Node build, links `~/.local/bin/pi-roam`, and enrolls nothing with Radius. On Windows the installer only prints the manual command, `powershell -c "irm https://pi.dev/roam/install.ps1 | iex"`, because that script has no unattended mode: it starts the server at the end and fails when the start fails.

## Shared files, one source

Roam reads agent files from `~/.config/pi/` on every platform; on Linux, an absolute `XDG_CONFIG_HOME` moves only its server config and plugins (`pi/server/`, `pi/plugins/`). It never reads `~/.pi/`, where the Pi CLI keeps its files. The installer fills the family folder like this:

| Destination in `~/.config/pi/` | Source in this repo                 | How                                                |
| ------------------------------ | ----------------------------------- | -------------------------------------------------- |
| `AGENTS.md`                    | `configs/pi/AGENTS.md`              | Copied, with a `.bak` of the old file              |
| `mcp.json`                     | `configs/pi/mcp.json`               | Copied, with a `.bak` of the old file              |
| `skills/`                      | `~/.agents/skills`                  | Symlink, as for every other tool                   |
| `prompts/`                     | `configs/pi-roam/prompts/` (if any) | Copied, with a `.bak` of a same-named local prompt |

`AGENTS.md` and `mcp.json` come straight from `configs/pi/`, so Pi and Roam cannot drift. This folder holds no copies and no symlinks of them: a copy would drift, and Git symlinks check out as plain text files on Windows. To change them, edit `configs/pi/` and rerun the installer.

`generate.sh` exports `~/.config/pi/prompts/` to `configs/pi-roam/prompts/`. It does not export `AGENTS.md` or `mcp.json`: when Roam's copy differs from `configs/pi/`, it prints a warning instead, because an older Roam copy would overwrite newer Pi edits.

Not managed: installed plugins (`plugins/`, `server/<name>/plugins/`), per-server settings (`server/<name>/pi.json`, `models.json`), and server data. `pi-roam paths` prints where this machine keeps them. These are live, per-machine state.

## Plugins

Plugins install on the running server from npm, git, or a folder:

```bash
pi-roam plugin install npm:<package>[@version]
pi-roam plugin install git:github.com/<owner>/<repo>[@ref]
pi-roam plugin install ./configs/pi-roam/plannotator-inbox
pi-roam plugin list
pi-roam plugin remove <source>
```

[`plannotator-inbox/`](plannotator-inbox/) is a real plugin, `jellydn.inbox`. It gives Roam agents the Plannotator Inbox on the server machine: send, read, search, resolve, and plans tools, each with its own switch. See its [README](plannotator-inbox/README.md).

For Inbox access without a plugin, add Plannotator's MCP server to `configs/pi/mcp.json`, then run `./cli.sh --with-tools=pi-roam` from that checkout (`install.sh` clones a fresh copy, so it would miss your edit). Do not edit `~/.config/pi/mcp.json` directly, because the installer overwrites it (the old file stays as `mcp.json.bak`). Pi CLI reads the same source file, so it gets the server too. Under launchd or systemd, use the full path to `plannotator`, because `~/.local/bin` is often not on `PATH` there:

```json
{ "mcpServers": { "plannotator-inbox": { "command": "plannotator", "args": ["inbox", "mcp"] } } }
```

To start your own plugin, scaffold one:

```bash
pi-roam plugin new ./my-plugin --name <you>.<plugin> --description "What it does"
```

Plugin names must use one-word parts (`jellydn.inbox`, not `my-ai-tools.inbox`), because Roam turns the name into tool names.

## Always-on server

`pi-roam` starts the server in the background under its own supervisor, which restarts it after a crash. It does not start at login. For an always-on server, run the foreground command `pi-roam server` under your service manager. Upstream ships no service unit. Both examples below are tested with Pi Roam 1.12.0: launchd on macOS, systemd on Ubuntu 24.04.

macOS, `~/Library/LaunchAgents/dev.pi.roam.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>dev.pi.roam</string>
	<key>ProgramArguments</key>
	<array><string>/bin/sh</string><string>-c</string><string>exec "$HOME/.local/bin/pi-roam" server</string></array>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><true/>
</dict>
</plist>
```

Load it with `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.pi.roam.plist`. launchd restarts the server after a crash, and `pi-roam restart` works as usual. `KeepAlive` also restarts it after `pi-roam stop`, so stop it with `launchctl bootout gui/$(id -u)/dev.pi.roam`.

Linux, `~/.config/systemd/user/pi-roam.service`:

```ini
[Unit]
Description=Pi Roam

[Service]
ExecStart=%h/.local/bin/pi-roam server
Restart=on-failure

[Install]
WantedBy=default.target
```

Enable it with `systemctl --user enable --now pi-roam` (add `loginctl enable-linger $USER` to keep it up after logout). systemd restarts the server after a crash. Restart and stop it with `systemctl --user restart pi-roam` and `systemctl --user stop pi-roam`: `pi-roam restart` exits the unit cleanly, so `Restart=on-failure` leaves it down while Pi Roam starts its own copy outside systemd.

## Remote access

The server listens on `http://localhost:8799` and trusts only loopback host names. Choose one way in:

- **Radius** (Earendil's optional paid relay): `pi-roam login --radius` signs the server in and turns on remote access from any browser. No tunnel or open port needed.
- **Your own tunnel or reverse proxy** (Cloudflare Tunnel, Caddy, nginx): point it at `http://localhost:8799`, then admit its host name with `pi-roam restart --public-host roam.example.com`. Under launchd or systemd, put the flag in the service command instead (`pi-roam server --public-host roam.example.com`), then reload the edited unit: `systemctl --user daemon-reload && systemctl --user restart pi-roam`, or `launchctl bootout gui/$(id -u)/dev.pi.roam` and `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.pi.roam.plist`. Do not use `pi-roam restart` there, because it can leave systemd. After you sign in, add the same name under Settings → Public address; the `--public-host` admission ends at `pi-roam stop`. The proxy must pass the browser's `Host` header and WebSocket upgrades (`/chord`). Caddy does both by default; nginx needs:

  ```nginx
  proxy_set_header Host $http_host;
  proxy_http_version 1.1;
  proxy_set_header Upgrade $http_upgrade;
  proxy_set_header Connection "upgrade";
  ```

  A proxy on another machine or outside a container also needs Roam to listen beyond loopback. `--host 0.0.0.0` lasts one start, so for an always-on service set `"host": "0.0.0.0"` in the server's `pi.json`, in the config folder that `pi-roam paths` prints (by default `~/.config/pi/server/default/`). Then firewall port 8799 so only the proxy can reach it: anyone who reaches the port skips the proxy's checks, and a host name is no access control. The hop from the proxy to Roam is clear text, sign-in tokens included, so keep it on a private network or a tunnel.

Sign in on the server machine with `pi-roam login --link`, which prints a one-time owner link valid for 10 minutes.
