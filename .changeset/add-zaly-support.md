---
"my-ai-tools": minor
---

Add Zaly as a default supported agent, installed and configured like Pi.

- `./cli.sh --yes` installs `@zaly/cli` and the shared MCP dependencies, then copies
  `configs/zaly/config.json` (shared MCP servers) and `AGENTS.md` to `~/.config/zaly/`.
- An existing `config.json` keeps its trust, model, and resource settings; the installer only
  adds the shared MCP servers, and user servers with the same name win.
- `./generate.sh` exports only the `mcp` block, so local project paths stay out of the repo.
