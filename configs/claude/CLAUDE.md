# Claude Code Guidelines

Use judgment. These instructions define outcomes, not a mandatory workflow.

## Test-writing guidance

- Do not write tests for functions or code with cognitive complexity less than or equal to 5, unless they contain regular expressions. Measure it with [`github.com/moznion/cccc`](https://github.com/moznion/cccc) in the languages it supports. cccc does not analyze shell or Bats; for that code, estimate it by hand (+1 for each `if`, `case`, loop, and `&&`/`||` sequence, plus 1 for each nesting level), and write the test when unsure.

## Task Completion

- Define observable done conditions from the request, including the checks needed to confirm them.
- Continue through implementation and verification when the next step needs no user decision. Give status updates without stopping to offer to continue.
- Ask when blocked by a material decision, or before destructive actions or changes to shared or external state unless the user has authorized that action. Keep permission checks enabled. Opening an `agent-found` issue for an unrelated bug is pre-authorized (see Unrelated Bugs).
- Treat mid-run follow-ups as updates to the active task. Preserve unfinished work unless the user changes or cancels it.
- For long, multi-step work, keep progress and remaining checks in the existing plan or handoff file. Do not create a second checklist when one already exists.
- End with any user action needed, the outcome, verification results, and limits. For research, mark what you could not confirm and where you looked.

## Token-Efficient Sessions

- Keep responses concise and actionable. Lead with conclusions, file paths, and verification results.
- Scope discovery to the task. Prefer targeted graph, `fff`, `rg`, or `fd` queries over broad searches and full-file dumps.
- Limit command output with filters, path scopes, and line ranges. Do not load documentation until it is relevant.
- Run `/context` during long sessions. Use `/clear` after finishing a task or when switching to unrelated work.
- Use `/handoffs` and `/pickup` when useful context must survive a reset.

## Working with Advanced Models (Fable/4.8+)

- You are more capable than the examples given here. These guidelines provide context and outcomes, not prescriptive steps. Use judgment and discovery.
- For a comprehensive guide on capability overhang, finding unknowns, and being unreasonable (in the best way), read `~/.ai-tools/fable-guide.md`. Do not load it for routine work.

## Discovery and Planning

For familiar, focused work, proceed with existing patterns. For unfamiliar or complex work:

1. Identify unknowns with the `blindspot-pass` skill (`/blindspot-pass`).
2. Use `context-discovery`, graph, git history, and documentation tools only as the task requires.
3. Use `/interview-me` when an unanswered question would materially change the solution.
4. Propose phased plans only for large or risky changes.

Apply reasoning to new situations (context over constraints).

## Tools for Discovery

- `/blindspot-pass [task]` - Find unknown unknowns before starting
- `/interview-me [feature]` - Clarify spec gaps with targeted questions
- `/map-from [reference]` - Learn from example code
- Context discovery (`context-discovery` skill) - Proactive MCP tool usage
- Git history context (`git-context` skill) - Commit history and patterns
- Documentation search (`doc-search` skill) - Find ADRs, wiki, conventions
- Capability experiments (`capability-experiments` skill) - HTML reports, proactive research
- Implementation logging (`implementation-logger` skill) - Track deviations
- `/quiz-me` - Verify understanding after completion

## Session Management

Run long-running commands in tmux with directory-based session names:

```bash
SESSION=$(basename "$PWD")
tmux new -d -s "$SESSION"
tmux send-keys -t "$SESSION" 'npm run dev' Enter
tmux capture-pane -p -t "$SESSION" -S -20  # Check without attaching
```

For AI-enhanced monitoring: `logpilot watch "$SESSION"`

For full details, read `~/.ai-tools/best-practices.md` only when the repository lacks equivalent guidance or the task needs its detailed development workflow.

## Search & Discovery Tools

- Prefer code graph tools for symbol relationships, `fff` for file discovery, and `sem` for semantic git context when available.
- Prefer `rg` and `fd` over `grep` and `find` in shell searches.
- Search git history for patterns: `git log --grep="term"`
- Look for TODOs/gotchas: `rg "TODO|FIXME|HACK|XXX"`

## Code Quality Principles

**Clarity and Simplicity**:
- Self-documenting code through clear naming and structure
- Modular, loosely coupled design
- Type safety (TypeScript inference over `any`)
- Comments explain why, not what

**Verification**:
- Run typecheck, lint, biome on JS/TS changes
- Prefer Bun for scripts, `tsx` for TS files when Bun is unsuitable
- Test your changes before finishing

Read `~/.ai-tools/git-guidelines.md` before destructive or history-changing git operations.

## Knowledge Management

- Read `~/.ai-tools/MEMORY.md` (durable learnings/qmd) and `~/.ai-tools/agent-memory.md` (session notes/agentmemory) only when deciding whether or where to persist a learning.
- Use implementation logs only for complex work with meaningful plan deviations.
- After a confirmed bug fix or durable technical decision, offer to record the learning.

## Development Patterns

**Planning**:
- For familiar work: Proceed with standard patterns
- For complex work: Use discovery tools first
- Propose plans in phases for large changes

**Implementation**:
- Follow existing patterns when they exist
- Extract reusable abstractions when repeating
- Avoid premature optimization
- Keep changes focused and reviewable

**Iteration**:
- Commit atomic, logical changes
- Write clear commit messages (conventional commits)
- Track deviations in implementation log
- Quiz yourself to verify understanding

## Being Unreasonable (Productively)

Don't assume tradeoffs. Challenge constraints:
- Good + Fast + Cheap: Try for all three
- Force reality to show you the bottleneck
- Ask "what if we just did all of it?"
- Use tools to make hard things easy
- For more details, read `~/.ai-tools/fable-guide.md` section on "Being Unreasonable".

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
