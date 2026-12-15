# OmniRoute configs

Managed setup for [OmniRoute](https://www.npmjs.com/package/omniroute), the local OpenAI-compatible routing server (`http://localhost:20128/v1`) that the clients in this repository already point at (OpenCode defaults to `omniroute/free`; Pi, Claude Code, Codex, Grok, and Factory carry the matching provider and placeholder key).

OmniRoute has no text configuration file to track. Its providers (API-key and OAuth connections), provider nodes, combos (`free`/`paid`/`premium`), model aliases, and API keys live in a SQLite database in its data directory (`$OMNIROUTE_DATA_DIR`, or `~/.omniroute` by default), encrypted at rest with `STORAGE_ENCRYPTION_KEY` from `~/.omniroute/.env`. This integration treats that directory as live runtime data and only ever exports a backup snapshot of it, on explicit opt-in.

## What is managed

After `generate.sh` runs with the opt-in export enabled, two files appear in this directory — and only then:

| File               | Contents                                                                                                                                                    |
| ------------------ | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `storage.sqlite`   | A database snapshot from `omniroute backup create`: settings, all provider connections and credentials, provider nodes, combos, model aliases, and API keys |
| `.env`             | The matching `STORAGE_ENCRYPTION_KEY`. Provider credentials are encrypted at rest, so the database is undecryptable on another machine without this key     |
| `backup-info.json` | Backup provenance (name and timestamp) written by `omniroute backup create`                                                                                 |

Run the export explicitly from a machine that has OmniRoute:

```bash
OMNIROUTE_EXPORT=1 ./generate.sh
```

The export asks OmniRoute for the snapshot (`omniroute backup create --name my-ai-tools-export`) instead of copying the live database, so it never reads a half-written WAL. It is the only export in `generate.sh` that carries credentials, which is why it is off by default.

## Why not the sync bundle?

OmniRoute also offers machine-to-machine config sync (`omniroute sync bundle`, `sync pull`, `sync import`). Verified against `omniroute@3.8.55` before this integration was written:

- `sync bundle` writes a small JSON bundle (settings, provider connections, combos, API keys — no call history), but `sync import` rejects it: _"the file is not a SQLite database… the JSON written by `sync bundle` cannot be imported here."_ No CLI path imports the bundle.
- `sync pull` (full backup archive) fails against a healthy local server with HTTP 500 (_"Failed to create full export"_).
- `backup create` + `sync import --dry-run` validates cleanly (connection/node/combo/API-key counts match the live server), and a throwaway instance started from the backup database plus `.env` served all providers. That is the path this export uses.

If a future OmniRoute version makes the bundle importable, prefer it: it is 100x smaller and carries no call/usage history. Until then, the backup database is the only proven restore path.

## The export is local-only

`storage.sqlite` decrypts (with `.env`) to every provider credential on the source machine, OAuth tokens included. This repository is public, so the export is **gitignored** (`configs/omniroute/storage.sqlite`, `configs/omniroute/backup-info.json`, `configs/omniroute/.env`) and must never be committed. Move the two files to the new machine over a trusted channel (encrypted disk, `scp` over SSH/Tailscale, password-manager attachment) — never through git, chat, or email.

## What is never exported, installed, or committed

- `call_logs/` (over 1 GB on a used install), `logs/`, `db_backups/`, `cache/` — request history and runtime state, inside the data directory but outside the backup snapshot
- The live `storage.sqlite-wal`/`-shm` — the export uses OmniRoute's own backup snapshot instead of copying the live, possibly mid-write database
- `cloudflared/`, `tailscale/`, tunnel and supervisor state — machine-specific networking, meaningless on another host

## Install

OmniRoute is off the default `-y` allowlist. An interactive run asks before it installs each optional tool, so answer yes for OmniRoute:

```bash
./cli.sh --with-tools=omniroute
```

For an unattended run, add `-y`. Note that `-y` also installs the default allowlisted tools:

```bash
./cli.sh -y --with-tools=omniroute
```

The installer installs the `omniroute` npm package when it is not on PATH and never writes to the data directory. The client configs managed by this repository need no change on the new machine: they already point at `http://localhost:20128/v1`.

## Restore on the new machine

```bash
# 1. First start initializes ~/.omniroute, then stop the server again.
omniroute                 # leave it running until the banner appears, then Ctrl+C

# 2. Place the exported snapshot and key (server stopped).
cp storage.sqlite ~/.omniroute/storage.sqlite
cp .env ~/.omniroute/.env
chmod 600 ~/.omniroute/storage.sqlite ~/.omniroute/.env

# Alternative to step 2, via the server API instead of file placement:
#   omniroute sync import <path-to-backup>/storage.sqlite

# 3. Start and verify: providers, combos, and a routed request.
omniroute
omniroute providers list
omniroute combo list
omniroute chat "ping"
```

Restoring replaces the new machine's database wholesale. Do not restore over a server that already has providers you care about without exporting it first.

## Security

- The exported pair (`storage.sqlite` + `.env`) is equivalent to your provider keys. Treat it like a credential dump: trusted channel only, delete stale copies, and re-export fresh after rotating provider keys.
- OmniRoute warns at startup that it listens on `0.0.0.0` with **no API-key requirement**, so any device that can route to the host can spend your providers. On untrusted networks bind loopback (`OMNIROUTE_SERVER_HOST=127.0.0.1` in `~/.omniroute/.env`) or set `REQUIRE_API_KEY=true` (the managed clients already send a placeholder key).
- A restore is only valid as a pair: database and `.env` from the same export. A database restored under a different `STORAGE_ENCRYPTION_KEY` loads, but its stored credentials will not decrypt.
