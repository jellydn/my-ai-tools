---

## "my-ai-tools": minor

Add OmniRoute as an optional supported tool: server installation from npm
(`omniroute`, the gateway the managed clients already default to) and an
opt-in database export behind `OMNIROUTE_EXPORT=1` — an
`omniroute backup create` snapshot (`storage.sqlite`) plus
`~/.omniroute/.env`, the pair needed to decrypt provider credentials on a
new machine. Off the default `-y` allowlist. The export holds OAuth tokens
and API keys, so it is gitignored and never committed; the installer never
writes to the app data directory, and restore is a documented manual step.
(Verified on omniroute 3.8.55: the JSON config-sync bundle cannot be
imported by the CLI, and `sync pull` fails with HTTP 500, so the backup
snapshot is the proven transfer path.)
