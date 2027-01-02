---
name: mac-disk-cleanup
description: "Free Mac disk space in two phases: clear rebuildable caches without asking, then propose larger deletions for approval. Report the space freed."
version: 1.0.0
author: my-ai-tools
license: MIT
compatibility: cline, claude, opencode, amp, codex, gemini, cursor, pi
hint: Use when a Mac (for example acx-mac or m1-mac) is low on disk space, or the user asks to clean up caches, build output, or old checkouts.
user-invocable: true
metadata:
  audience: all
  workflow: maintenance
  related_skills: [tmux]
---

# Mac Disk Cleanup

Free disk space on a developer Mac without breaking live work. Phase 1 clears caches that tools rebuild by themselves. Phase 2 lists larger items with their sizes and deletes only what the user approves.

Run every command on the Mac itself (a runner, a satellite, or the user's shell). The examples use acx-mac and m1-mac, but nothing here is specific to them.

## Rules

- **Never stop, kill, or restart a process.** If something is in use, skip it and say so.
- **Check before each delete.** Use `lsof` and `ps` to confirm that no process uses the folder. Other agents or threads may be building on the same Mac.
- **Phase 1 needs no approval. Phase 2 always does.** When unsure which phase an item is in, treat it as Phase 2.
- **Measure before and after** with `df`, and report the difference.
- Do not use `sudo`. Do not touch system folders, `~/Library/Containers`, Mail, Photos, or iCloud data.

## Step 1: Measure

Run the read-only survey script from this skill on the Mac. If the skill is not installed there, copy `scripts/survey.sh` to the Mac first.

```bash
bash scripts/survey.sh > /tmp/disk-survey-before.tsv      # roots default to ~/src ~/Projects
bash scripts/survey.sh ~/src ~/Projects ~/work > /tmp/disk-survey-before.tsv   # other roots
bash scripts/survey.sh --home --min-mb 200 > /tmp/disk-survey-before.tsv      # options
```

On m1-mac a run without the home section took about 50 seconds. `--home` also measures every home folder, which added about 3 minutes there, so add it only when the other sections do not explain the used space. `--home` skips `~/Library`; the `large` section measures the known large folders there, such as Kiri. `--min-mb N` sets the smallest build folder to list (default 50 MB). The smaller folders are summed into one row.

**Check that the last row is `end`.** If the survey runs in a background job and the shell ends the job, the output stops early with no error. Run it in the foreground or in tmux.

It deletes nothing. Each row is `section<TAB>size_kb<TAB>detail<TAB>path`. The sections always come in the same order, and the rows are sorted by size and then path, so two runs on an unchanged disk give the same output. Compare two runs with `diff`.

| Section | Rows |
| --- | --- |
| `free` | Free KB on the data volume. Record it as the baseline. |
| `cache` | Rebuildable caches, which are the Phase 1 candidates. |
| `large` | Known large folders that are Phase 2 candidates: Hugging Face and Ollama models, Android AVDs, Amp orb snapshots (`~/.local/state/amp-orbs`, 84 GiB on one Mac), the Kiri VM disk (`~/Library/Application Support/Kiri`, 57 GiB), OrbStack, Colima, and Playwright browsers. |
| `tmp` | `acx-*` folders more than 3 days old, in two rows that always print: stale, and in use (the folder name appears in a running command, such as a `postgres -D` data folder). A row with a count and size 0 lists empty folders. Also compile caches in `$TMPDIR`. |
| `docker` | `docker system df`. The detail column holds Docker's own sizes. Also one `buildx:<name>` row for each buildx builder that does not use the `docker` driver, such as a `docker-container` builder; `docker system df` does not count their build cache. Builders that share one BuildKit node (on m1-mac, `kiri` and `kiri-build`) are measured once; prune one of them. A Docker context whose socket is gone (for example, after an uninstall) gets an `error:` row, because buildx cannot load its builder; do not prune it, and tell the user. The survey reads builders from `~/.docker/buildx/instances` and their state from `docker ps`, and never runs `buildx ls` or `inspect`. On Kiri, `docker system df` resumes a paused BuildKit container, so when a builder is paused the survey leaves `docker system df` out and prints a `system df` row that says so. Ask the user before you run `docker system df` then. A `buildx` row says that buildx is missing. |
| `node` | Installed mise Node versions. Alias symlinks such as `lts` are skipped. |
| `home` | Only with `--home`: the 25 largest entries in the home folder, without `~/Library` and the build roots. |
| `build` | Cargo `target/`, `node_modules`, and `.venv` folders. The detail column holds the last Git activity date (UTC), found from the checkout's Git `index`, `HEAD`, and `logs/HEAD`, and from worktrees too. |
| `end` | Always the last row. |

**`node_modules` sizes are upper bounds on APFS.** `du` counts cloned files in full, and pnpm clones files from its store, so on m1-mac a 40 GiB `node_modules` total freed only 1 to 2 GiB. Report the `df` change.

Apart from the `tmp` rows, the script does not check whether folders are in use. Do that with `lsof` and `ps` before each delete. `lsof +D` misses the data folders of running servers such as Postgres; `ps axo args` shows them. It cannot measure folders that macOS protects without Full Disk Access.

If the user has FolderLens, it can find build output fast. Its headless mode writes a tree and a screenshot:

```bash
/Applications/FolderLens.app/Contents/MacOS/FolderLens --scene aggressive --size 520x1400 \
  --tree /tmp/folderlens-tree.json --snap /tmp/folderlens.png
```

Full paths and sizes are in `~/Library/Application Support/FolderLens/sizes.tsv`. **FolderLens sizes can be stale**: confirm each one with `du -sh` before you propose it.

Before Phase 1, record which tools are busy. Match the process name (`comm`), not the arguments: arguments contain paths such as `~/.cargo/bin` in `PATH`, `/opt/homebrew`, and `node_modules`, so a pattern such as `bun` or `brew` matches almost every process.

```bash
ps -axco pid,etime,comm | awk 'NR == 1 || $3 ~ /^(cargo|rustc|pnpm|npm|bun|yarn|brew|uv|pip3?|docker|buildkitd|postgres|node)$/'
```

## Step 2: Phase 1, rebuildable caches (no approval)

Run each command separately, so that one failure does not stop the others. Skip a tool that is not installed.

```bash
npm cache clean --force           # clears only ~/.npm/_cacache
brew cleanup -s --prune=all
pip3 cache purge
uv cache clean
bun pm cache rm
yarn cache clean
docker image prune -f             # dangling images only
xcrun --find simctl >/dev/null 2>&1 && xcrun simctl delete unavailable   # needs full Xcode
rm -rf ~/Library/Developer/Xcode/DerivedData/*
```

**Docker build cache:** `docker builder prune` needs buildx. If the survey has a `buildx missing` row, skip it. Otherwise prune the current builder, then each builder in the survey's `buildx:<name>` rows, because `docker system df` counts only the default builder (on one Mac it showed `Build Cache 0B`, but the `kiri` builder, on node `kiri-build0`, held 9.8 GB). Skip a builder while a build runs on it, and skip a builder that the survey does not measure (stopped, paused, or no container): the rules forbid starting processes, and buildx commands can start a stopped builder. On Kiri, **any `docker buildx ls`, `inspect`, or prune starts the `kiri-build0` container**, because Kiri starts its BuildKit container when a client asks the default builder for its state. Plain `docker builder prune` acts on the current builder, so run it only when every `buildx:<name>` row is measured; check states with `docker ps -a --filter name=buildx_buildkit_`.

```bash
docker builder prune -f
docker buildx prune --builder kiri -f    # one command per buildx:<name> row; --builder takes the builder name, not the node
```

**pnpm:** each pnpm version prunes only its own store. Find the stores from the survey's `cache` rows (`ls ~/Library/pnpm/store ~/.local/share/pnpm/store` shows `v3`, `v10`, and so on), then prune each store with the matching version.

**pnpm commands can download pnpm.** Under Corepack, any `pnpm` command, even `pnpm store path`, can download a pnpm version first (one run got pnpm 12). Do not run `pnpm store path`. Set `COREPACK_ENABLE_NETWORK=0` so that Corepack uses only the versions it already has; `npx -y pnpm@10` downloads pnpm 10 on purpose.

```bash
COREPACK_ENABLE_NETWORK=0 pnpm store prune
COREPACK_ENABLE_NETWORK=0 pnpm store prune --store-dir ~/.local/share/pnpm/store/v10    # if it exists
npx -y pnpm@10 store prune --store-dir ~/Library/pnpm/store/v10   # v10 stores need pnpm 10; downloads it
```

Under mise, plain `pnpm` can fail because the active Node has no pnpm. Use `mise exec pnpm@<version> -- pnpm store prune`.

**cargo:** delete only the extracted sources and checkouts. Cargo downloads them again when needed. Skip this step if `cargo` or `rustc` is running. Match the whole process name: `pgrep -f` always matches on macOS, because arguments show `PATH` or `CARGO_HOME` with `~/.cargo`, and a word match such as `rg -w cargo` also matches `cargo-nextest`.

```bash
ps -axco comm | rg -x 'cargo|rustc' || rm -rf ~/.cargo/registry/src ~/.cargo/git/checkouts
```

**Unused npx packages:** `npm cache clean` does not touch `~/.npm/_npx`, which can hold gigabytes. Keep every entry that a running process uses (MCP servers often run from it):

```bash
in_use=$(ps axo args | rg -o '_npx/[0-9a-f]+' | sort -u)
for d in ~/.npm/_npx/*; do
  h=$(basename "$d")
  echo "$in_use" | rg -q "$h" && { echo "keep $h"; continue; }
  lsof +D "$d" >/dev/null 2>&1 && { echo "keep $h (open files)"; continue; }
  rm -rf "$d"
done
```

**Stale temp folders in `$TMPDIR`:** delete test leftovers older than 3 days, such as `acx-*`, plus `node-compile-cache` and `tsx-cache*`. Skip folders that a process has open or that a running Postgres uses as its data folder (for example live `acx-pgtest.*`). Do not touch VM files such as smolvm guest RAM files.

```bash
cd "$TMPDIR" || exit
live=$( { lsof +D "$PWD" 2>/dev/null | awk 'NR>1 {print $NF}'; ps axo args | rg -o -- '-D \S+' | cut -c4-; } | sort -u)
find . -maxdepth 1 -mindepth 1 -name 'acx-*' -mtime +3 | while read -r d; do
  echo "$live" | rg -qF "${d#./}" && { echo "skip in use: $d"; continue; }
  rm -rf "$d"
done
rm -rf node-compile-cache tsx-cache*
```

Run the survey again and report the Phase 1 result before you continue.

## Step 3: Phase 2, larger items (ask first)

Take the candidates from the survey's `large`, `build`, `node`, `docker`, and `home` rows, confirm each size with `du -sh`, and show the user one table: path, size, last used, and the risk of deleting it. Delete only the rows the user approves. Check each approved item again with `lsof` and `ps` immediately before you delete it.

| Item | How to find it | Check before deleting |
| --- | --- | --- |
| Rust `target/` in projects not used in the last day | FolderLens `sizes.tsv` paths ending in `/target`, or `fd -HI -t d '^target$' ~/src ~/Projects` | Folder has `CACHEDIR.TAG` or a sibling `Cargo.toml`; `lsof +D` shows no user; no `cargo` process uses it as its cwd or `--target-dir`. The next build is a full rebuild. |
| `node_modules` and `.venv` in idle projects | `fd -HI -t d '^(node_modules\|\.venv)$' --max-depth 4 ~/src ~/Projects` | No dev server runs from the project. Judge "idle" by the Git `index`, `HEAD`, and `logs/HEAD` times and by source file times, not by the folder time. |
| Old mise Node versions | `mise ls node` | No `mise.toml`, `.tool-versions`, `.nvmrc`, or `.node-version` pins it, and no process runs from it. Remove with `mise uninstall node@<version>`. |
| Old checkouts in `~/src/tries` | `du -sh ~/src/tries/* \| sort -rh` | See [Old checkouts](#old-checkouts). |
| Playwright browsers | `large` row `~/Library/Caches/ms-playwright` | No test run is active. |
| Docker unused volumes and tagged images | `docker system df -v` | Volumes can hold database data. List them by name and ask about each one. |
| Hugging Face and Ollama models | `large` rows `~/.cache/huggingface`, `~/.ollama/models` | No running process loads them: `lsof +D <folder>` shows memory-mapped model files, and `ps axo args \| rg -i 'llama\|ollama\|mlx\|vllm\|huggingface'` shows servers such as `llama-server -m <model>`. Large and slow to download again. |
| Amp orb snapshots (84 GiB on one Mac) | `large` row `~/.local/state/amp-orbs`, then `du -sh ~/.local/state/amp-orbs/* \| sort -rh` | `lsof +D` shows no user. Ask which orbs the user still needs; a deleted snapshot cannot be resumed. |
| VM images and Android AVDs (example: the `acx-pixel7` emulator image, 13 GB on acx-mac) | smolvm folders, `large` row `~/.android/avd` (`emulator -list-avds`) | No VM or emulator is running (`ps -axco comm \| rg -i 'qemu\|emulator'`). The AVD must be created again, and its emulator data is lost. |
| VM disks and large app data (example: the Kiri VM disk, 57 GiB on one Mac) | `large` rows for Kiri, OrbStack, and Colima; `du -sh ~/Library/Application\ Support/* \| sort -rh` for other apps | The app is not running (`ps -axco comm \| rg -i <app>`). Ask what the data holds; a VM disk holds every container and volume, and app data can be the user's only copy, so prefer clearing it in the app. |

### Old checkouts

In a checkout, most of the space is usually source and Git data, so deleting only its build output frees little. List the worktrees with `git worktree list`; all worktrees of a repository share its branches, so check each checkout by its own `HEAD`. Before you delete a whole checkout:

1. Check for commits that are not on a remote: `git log HEAD --not --remotes --oneline` in that checkout. `git log --branches` counts every branch of the shared repository, so it is wrong for a worktree. If you delete a main checkout (its `.git` is a folder), its other branches go too, so also run `git log --branches --not --remotes --oneline` there, and do not delete it while other worktrees use it. If any commits exist, do not delete the checkout; tell the user.
2. Check for local-only work: `git status --porcelain` and `git stash list`.
3. Back up local-only work to `~/Backups/tries-cleanup-<YYYY-MM-DD>/<checkout>/`: untracked files and scripts, the diff of tracked changes (`git diff HEAD > changes.patch`), and each stash (`git stash show -p stash@{N} > stash-N.patch`).
4. Confirm that no process uses it (`lsof +D`, `ps`), then delete it. Remove a worktree with `git -C <main checkout> worktree remove <path>` (add `--force` only after the backup), not `rm -rf`, so that Git also removes its metadata and its branch lock.

## Step 4: Report

Report:

- Free space before and after, from the survey's `free` row or `df` (state GiB, because `df -h` uses binary units and FolderLens uses decimal GB).
- What each step freed, as a short table.
- What you skipped and why (in use, recent, pinned).
- Where backups are.
- What still needs a decision, with sizes.

## Pitfalls

- **Frequent cleanups make Phase 1 small.** The large wins are usually Rust `target/` folders (99 GiB on m1-mac in one run), old toolchains, and old checkouts.
- **macOS protects some folders.** `du` cannot read Containers, Group Containers, Mail, Photos, or system data without Full Disk Access for the terminal. On acx-mac about 200 GB in use could not be measured. Tell the user to grant Full Disk Access or to check System Settings > General > Storage.
- **`du` and `df` disagree.** APFS clones and local Time Machine snapshots mean that deleting 99 GiB can free less (86 GiB in one run). Report the `df` number.
- **Docker prunes free space inside a VM, not on macOS.** Docker on macOS runs in a VM (Docker Desktop, OrbStack, Colima, Kiri, and others). Pruning images, volumes, and build cache frees space only inside the VM disk image. If the image does not support discard (TRIM), macOS free space barely changes: on m1-mac, pruning 19 GB in the Kiri `data.img` (24 GiB) gave 1 GiB. Docker reuses that space, but to return it to macOS, the VM must stop and its disk image must be compacted. Ask the user before you do that. Report the `df` change, not the prune total.
- **Free space moves on its own.** Other work on the Mac writes to disk while you clean. Measure right before and right after each step.
- **`ps | grep` matches itself and paths in arguments.** Match process names with `ps -axco comm`. Use `ps axo args` only to find paths, such as `postgres -D` data folders and `_npx` entries.
- **`fd` skips gitignored folders by default.** Use `fd -HI`, or build output measures as 0.
- **Folder modified times are a poor "last used" signal.** Use Git metadata and source file times.
- **`lsof +D` is slow on large `node_modules` trees.** Run it per folder, and expect a long delete loop.
- **Cargo caches can come back in minutes** when another build is running, even if `ps` found nothing a moment earlier.
- **Some tools are missing.** With only the Command Line Tools, `xcrun simctl` does not exist; the Phase 1 command skips it. Without buildx, `docker builder prune` fails; skip it. On acx-mac, `~/.docker/cli-plugins/docker-buildx` was a broken link to an uninstalled OrbStack, and the survey's `buildx` row names such a link. Kiri ships its own buildx (`/Applications/Kiri.app/Contents/Resources/bin/cli-plugins/docker-buildx`). Ask the user before you change the link.
- **macOS shell differences:** BSD tools differ from GNU tools (for example, `head -0` fails). Prefer simple, portable flags.
