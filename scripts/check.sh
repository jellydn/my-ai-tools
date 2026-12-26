#!/usr/bin/env bash
# One fast feedback command for agents and CI: lint, typechecks, shell checks, and the CI test set.
# Usage: bun run check   (exits non-zero if any step fails; prints only failing steps' output)
set -uo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2

[ -d configs/claude/hooks/node_modules ] || bun install --frozen-lockfile --cwd configs/claude/hooks >/dev/null

logs="$(mktemp -d)"
trap 'rm -rf "$logs"' EXIT
names=()
pids=()

step() { # step <name> <command...> - starts a step in the background
	names+=("$1")
	"${@:2}" >"$logs/${#names[@]}.log" 2>&1 &
	pids+=("$!")
}

step "biome" bunx biome ci .
step "typecheck" bun run typecheck
step "typecheck hooks" bun run --cwd configs/claude/hooks typecheck
step "shell checks" scripts/check-conventions.sh
step "profile sync" scripts/sync-token-efficiency.sh --check
step "code-taste tests" bun test tests/code-taste.test.ts tests/retriever.test.ts
step "rag tests" bun run test:rag
step "pr-recap tests" bun test tests/pr-recap-render.test.ts
# Files run in parallel; tests inside a file stay serial because they share per-file setup.
step "bats (CI set)" bats --jobs 4 --no-parallelize-within-files tests/pr_*.bats tests/generate.bats tests/sh_reexec.bats

failed=0
for i in "${!pids[@]}"; do
	if wait "${pids[$i]}"; then
		echo "ok   ${names[$i]}"
	else
		echo "FAIL ${names[$i]}"
		sed 's/^/     /' "$logs/$((i + 1)).log" | tail -40
		failed=1
	fi
done
exit "$failed"
