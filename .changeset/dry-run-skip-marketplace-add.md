---
"my-ai-tools": patch
---

`cli.sh --dry-run` no longer adds the Claude Code plugin marketplace for real. The marketplace check ran `claude plugin marketplace add` outside the dry-run wrapper, which cloned the marketplace into `~/.claude/plugins` and edited `~/.claude/settings.json`.
