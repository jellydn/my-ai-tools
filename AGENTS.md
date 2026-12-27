# Agent Instructions

## What This Is

Monorepo for **my-ai-tools** — source-of-truth configs for 14+ AI coding assistants (Claude Code, OpenCode, Amp, Codex, Gemini, Antigravity, Cursor, Cline, Grok, etc.). It installs configs to `~/.claude/`, `~/.config/opencode/`, `~/.pi/`, etc. and exports them back via `generate.sh`. Per-tool configs live in `configs/<tool>/`.

## Essential Commands

```bash
./cli.sh --dry-run                                    # Preview install plan — ALWAYS run first
./cli.sh                                              # Install configs into $HOME
./generate.sh --dry-run                               # Preview export
./generate.sh                                         # Export local configs from $HOME back to repo
./scripts/sync-token-efficiency.sh --check            # Verify profiles are in sync (exit 1 if stale)
biome check --write .                                 # Format JS/TS/JSON/CSS
bun run check                                         # CI gate (~15s): biome, typechecks, shell checks, CI tests
scripts/check-conventions.sh                          # bash -n + shellcheck on all .sh; conventions on the installer
bats tests/                                           # Run ALL functional tests locally
bats tests/cli.bats                                   # Run a single test file
```

## Workflow

```bash
./cli.sh --dry-run  →  git diff  →  ./cli.sh  →  git diff  →  commit
```

Never run `./cli.sh` without `--dry-run` first. Config validation runs automatically and warns on failures.

## cli.sh Flags

- `--dry-run` — side-effect-free preview
- `--backup` / `--no-backup` — backup existing configs (auto-prompted interactively)
- `-y` / `--yes` — non-interactive; installs Amp, Pi, Zaly, Codex, OpenCode, Claude, Grok, qmd, rtk, ctx, open-cursor, ai-switcher, open_code_review, and Plannotator, plus shared skills, applicable MCP/plugin config, and declared integration dependencies. ctx installs without history import. Auto-activated in CI/piped input. Other standalone catalog entries remain optional; user-memory stays opt-in.
- `--with-tools=name,...` — opt into extra catalog CLIs such as fx or cursor.
- `--with-integrations` — bundled config, plugins, skills, MCPs, and their prerequisites (default); can replace existing config.
- `--without-integrations` — standalone CLIs only; leaves existing config unchanged.
- `--migrate-gemini` — one-step Gemini→Antigravity CLI migration
- `--rollback` — restore from the most recent `$HOME/ai-tools-backup-{timestamp}`
- `-v` / `--verbose` — verbose logging
- `-h` / `--help` — print usage options and exit

## Testing

- **Run `bun run check` before you say a task is done.** CI runs the same command. Its bats set is only `tests/pr_*.bats tests/generate.bats tests/sh_reexec.bats`.
- `tests/pr_install_snapshot.bats` compares the installed file tree to `tests/fixtures/install-tree.txt`. After an intended install change, run `UPDATE_SNAPSHOT=1 bats tests/pr_install_snapshot.bats` and review the diff.
- Running `bats tests/` locally executes many more files (skill/tool-specific) that CI does NOT run — don't assume CI coverage is complete.
- `pre-commit run --all-files` runs: trailing-whitespace, end-of-file-fixer, check-yaml, check-added-large-files, oxfmt (Markdown/YAML only; Biome owns JS/TS/JSON/CSS).
- `lib/` modules must stay **under 1000 lines** — `tests/pr_install_deps.bats` enforces it.

### macOS host: run bats via microsandbox

macOS `getcwd`/directory issues can break `bats` on the host. Use a read-only sandbox:

```bash
msb run -m 512M -v "$(pwd):/project:ro" ubuntu -- \
  bash -c 'apt-get update -qq && apt-get install -y -qq bats && cd /project && bats tests/'
```

On the cloud VM `bats` is preinstalled — run `bats tests/` directly.

## Test-writing guidance

- Do not write tests for functions or code with cognitive complexity less than or equal to 5, unless they contain regular expressions. Measure it with [`github.com/moznion/cccc`](https://github.com/moznion/cccc) in the languages it supports. cccc does not analyze shell or Bats; for that code, estimate it by hand (+1 for each `if`, `case`, loop, and `&&`/`||` sequence, plus 1 for each nesting level), and write the test when unsure.

## Shell Script Conventions (enforced in cli.sh, generate.sh, lib/)

`scripts/check-conventions.sh` checks the first four (plus `bash -n` and shellcheck); read its FAIL message. Allow an exception with `# conventions-ok: <reason>`.

- Entry points: source `lib/require_bash.sh`, then `set -e`, then `lib/common.sh`.
- PATH: `ensure_dir_on_path "<dir>"`, never `PATH=`.
- Dry-run: wrap side effects in `execute()` / `execute_quoted()`.
- Paths: `$HOME` or relative, never absolute home paths.
- **Installer layout**: per-tool installers live in `lib/install.sh`; prerequisites (runtimes, formatters, MCP binaries) live in `lib/install-deps.sh`, which `lib/install.sh` **must source** (`source "$(dirname "${BASH_SOURCE[0]}")/install-deps.sh"`).
- **New installers**: register in the ordered `INSTALL_SEQUENCE` table in `cli.sh` (`"<allowlist-key>:<installer>"`). The `-y` allowlist matches the `<allowlist-key>` portion; extra tools must be optional. Do not add another `if tool_allowed` block.
- Quote all variables, use `local`, and use `log_info`/`log_success`/`log_warning`/`log_error` for output.

## Key Gotchas

- `cli.sh` auto-detects installed tools and skips missing ones — it won't install configs for tools you don't have.
- `generate.sh` exports _from_ `$HOME` _to_ the repo; it only copies tools it finds installed.
- `--yes` in CI/non-TTY shells can install the default CLIs (Amp, Pi, Zaly, Codex, OpenCode, Claude, Grok, qmd, rtk, ctx, open-cursor, ai-switcher, open_code_review, Plannotator) and integration dependencies over the network and copy config/skills. Use `--without-integrations` for standalone CLIs only. To exercise config copy deterministically, source the script and call its copy functions against a throwaway `HOME`:
  ```bash
  H=$(mktemp -d); mkdir -p "$H/.cursor" "$H/.config/opencode" "$H/.codex"
  ( export HOME="$H" DRY_RUN=false YES_TO_ALL=false; source ./cli.sh; copy_configurations )
  find "$H" -type f   # verify configs landed
  ```
  `copy_claude_configs` always runs; other tools only copy when detected. Do NOT run copy functions with `set -u` — `lib/common.sh` references optional vars like `MSYSTEM`.
- MCP servers come from the central registry `configs/mcp-registry.json`. Prefer it over the legacy fallback.
- Configs are validated with `jq` before install; failures warn but don't block (unless you decline the prompt).
- `safe_copy_dir()` (lib/common.sh) auto-excludes `node_modules`, `cache`, `*.sqlite`, etc.
- The `## Token Efficiency` section in `configs/**/AGENTS.md` and `configs/**/GEMINI.md` is generated from `configs/token-efficiency.md`, and the `## Experiment Workspaces` section in those profiles, `configs/claude/CLAUDE.md`, and the root `AGENTS.md`/`GEMINI.md` is generated from `configs/experiment-workspaces.md`. The `## Test-writing guidance` section in those profiles, `configs/claude/CLAUDE.md`, and the root `AGENTS.md` is generated from `configs/test-writing-guidance.md`, and the `## Unrelated Bugs` section in the same files is generated from `configs/unrelated-bugs.md`. Edit the canonical file and run `./scripts/sync-token-efficiency.sh` — the profiles stay standalone on purpose, since eager `@file.md` imports cost tokens every session.
- Backups go to `$HOME/ai-tools-backup-{timestamp}`; last 5 are kept.
- Gemini CLI is deprecated for Google One/unpaid tiers (June 18, 2026 cutoff). Migrate to Antigravity CLI.

## Git Safety

- Prefer `git add <specific-files>` over `git add -A`.
- Never force-push, rewrite history, or run destructive resets without explicit approval. See `configs/git-guidelines.md`.

## Experiment Workspaces

- When the [`try` CLI](https://github.com/tobi/try) is available, use it to create isolated experiment directories and Git worktrees. my-ai-tools does not install it.
- Load the shell integration in the shell that runs your commands: `eval "$(try init)"` for bash/zsh. Without it, `try` only prints shell commands. If the wrapper cannot run (for example, no `/dev/tty`), use the fallbacks below.
- Run `try . <name>` from the repository root for a worktree, or `try clone <url> [name]` for an external repository. Confirm that the new directory is a worktree or clone before editing; `try` can hide worktree creation failures. For a PR clone, also verify that HEAD matches the requested PR revision; a failed fetch can leave the default branch checked out. If creation fails, diagnose it and use the fallback with a new path.
- For a fresh experiment, run `try <name>` and press Ctrl-T in the interactive selector to create a directory; selecting an existing match does not create one. `try new <name>` is a search, not a creation subcommand. Without a terminal, create a new date-prefixed directory under `${TRY_PATH:-$HOME/src/tries}` with `mkdir` instead; choose an unused path.
- Worktrees and fresh experiments use date-prefixed names under `$TRY_PATH` (default: `~/src/tries`). A clone with a custom name uses that name without a date prefix; an unnamed clone uses `YYYY-MM-DD-<user>-<repo>`. Use the printed path in later commands; directory changes apply only to the invoking shell.
- `try .` worktrees and `try clone` of a pull request URL start on a detached HEAD. Run `git switch -c <branch>` in the experiment directory before you commit.
- Keep experiments under the tries directory instead of ad hoc `/tmp` folders. When `try` is unavailable or unsuitable, use `git worktree add -b <branch> <path>` for a repository with a commit, `git clone <url> <path>` for an external repository, or `mkdir` for a fresh experiment.

## Unrelated Bugs

- If you find a bug that is not related to the current change, do not stop to fix it.
- Tell me about it in one line.
- Open a GitHub issue with `gh issue create --label agent-found --title "<title>" --body-file - <<'AGENT_FOUND_EOF'`, then the body, then a line with only `AGENT_FOUND_EOF`. The quoted delimiter stops the shell from running backticks or `$(...)` in the body. Do not put backticks, `$`, `\`, or double quotes in the title. Include the file path, the symptom, and how to reproduce it.
- If the `agent-found` label does not exist, create it first with `gh label create agent-found --description "Bug found by an agent during unrelated work"`.
- If you cannot create the issue, list the bug in your final message.
