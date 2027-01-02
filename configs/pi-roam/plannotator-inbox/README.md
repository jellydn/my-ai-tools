# Plannotator Inbox

This Pi Roam plugin (`jellydn.inbox`) gives Roam agents the [Plannotator](https://plannotator.ai) Inbox on the machine that runs the Roam server. Agents send messages and questions to the person, read the replies, search threads, resolve messages, and list plans.

## Tools

Each tool has its own switch on the plugin's page in Roam. All are on by default.

| Tool | What it does | Plannotator command |
| --- | --- | --- |
| `jellydn__inbox__tools__send` | Sends a message or a question | `inbox call send_message` |
| `jellydn__inbox__tools__read` | Reads a thread and its replies | `inbox call read_thread` |
| `jellydn__inbox__tools__search` | Searches threads | `inbox call search` |
| `jellydn__inbox__tools__resolve` | Marks a message as done | `inbox call resolve_message` |
| `jellydn__inbox__tools__plans` | Lists plans, or shows one | `inbox plans list/show --json` |

The server runs the `plannotator` CLI once per call and passes the Roam session as `--session`, so each thread stays with the session that wrote it. Only a session's agents can call the tools.

## Requirements

- Pi Roam 1.12 or later.
- Plannotator on the Roam machine. The plugin also looks in `~/.local/bin`, because launchd and systemd often leave it off `PATH`.
- The Inbox turned on once by the person (`plannotator inbox --open`). Until then, each call answers that the Inbox is off.

## Install

```bash
pi-roam plugin install ./configs/pi-roam/plannotator-inbox --yes
pi-roam plugin list   # jellydn.inbox  on
```

## Develop

```bash
cd configs/pi-roam/plannotator-inbox
npm install --ignore-scripts
npm run check   # TypeScript, Biome, pi-roam plugin check
npm test        # unit tests and an end-to-end test on a test server
```

The tests use a fake `plannotator` on `PATH`, so they never touch your real Inbox. The end-to-end test copies the plugin to a temp folder with `node_modules` one level above it, because Pi Roam 1.12's build refuses a built-in contract reached through the plugin's own `node_modules`.
