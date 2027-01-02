---
"my-ai-tools": minor
---

Add Pi Roam (alpha) as an optional tool behind `--with-tools=pi-roam`, off the default `-y` allowlist. The installer runs the upstream server installer, copies Pi's `AGENTS.md` and `mcp.json` from `configs/pi/` into Roam's `~/.config/pi/`, links `~/.config/pi/skills` to the shared skills, and `generate.sh` exports Roam prompts. `configs/pi-roam/` documents always-on and remote use and ships `jellydn.inbox`, a Roam plugin that gives agents the Plannotator Inbox tools.
