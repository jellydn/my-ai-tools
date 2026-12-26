---
"my-ai-tools": patch
---

Link npm-based CLIs that Bun installs (such as Pi and Codex) into `~/.local/bin`, so fish and other shells that do not search `~/.bun/bin` can find them after `install.sh -y`.
