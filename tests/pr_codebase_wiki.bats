#!/usr/bin/env bats

setup() {
	REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
	EVIDENCE="$REPO_ROOT/skills/codebase-wiki/scripts/evidence.sh"
	FIXTURE="$BATS_TEST_TMPDIR/repo"
	mkdir -p "$FIXTURE"
	cd "$FIXTURE"
	git init -q
	git config user.email eval@example.com
	git config user.name eval
	printf '.env.test\nfixtures/\n__pycache__/\n' >.gitignore
	mkdir -p src sub
	echo 'export const a = 1' >src/a.ts
	echo 'export const b = 1' >src/b.ts
	echo 'x' >sub/s.txt
	commit "code"
}

commit() {
	git add -A
	git commit -qm "$1"
	git rev-parse HEAD
}

write_page() {
	local checked="$1" verified="$2" extra="${3:-}"
	mkdir -p wiki/features
	cat >wiki/features/a.md <<EOF
---
title: "A"
type: feature
sources: [src/a.ts]
depends_on: [src/b.ts, .env.test]
checked_at: $checked
verified_at: $verified
$extra
---

# A
EOF
}

@test "dirty: clean tree with untracked wiki and unrelated folders" {
	mkdir -p wiki .planning
	echo w >wiki/p.md
	echo n >.planning/notes.md
	run "$EVIDENCE" dirty --evidence src/a.ts
	[ "$status" -eq 0 ]
	[[ "$output" == *"INFO ?? .planning/notes.md"* ]]
	[[ "$output" != *"wiki/"* ]]
}

@test "dirty: a tracked change anywhere blocks, even from a subdirectory" {
	echo changed >>src/b.ts
	cd sub
	run "$EVIDENCE" dirty --evidence src/a.ts
	[ "$status" -eq 1 ]
	[[ "$output" == *"BLOCK  M src/b.ts"* ]]
}

@test "dirty: status.showUntrackedFiles=no does not hide or break the check" {
	git config status.showUntrackedFiles no
	echo new >src/c.ts
	run "$EVIDENCE" dirty --evidence src
	[ "$status" -eq 1 ]
	[[ "$output" == *"BLOCK ?? src/c.ts"* ]]
}

@test "dirty: --evidence ./src/, src/., and src// match like src" {
	echo '{}' >src/input.json
	for e in ./src/ src/. src//; do
		run "$EVIDENCE" dirty --evidence "$e"
		[ "$status" -eq 1 ]
		[[ "$output" == *"BLOCK ?? src/input.json"* ]]
	done
	run "$EVIDENCE" dirty --evidence ../src
	[ "$status" -eq 2 ]
}

@test "dirty: a glob character in --evidence stays literal" {
	echo x >sample1.json
	commit "root sample" >/dev/null
	echo '{}' >'src/sample*.json'
	run "$EVIDENCE" dirty --evidence 'src/sample*.json'
	[ "$status" -eq 1 ]
	[[ "$output" == *'BLOCK ?? src/sample*.json'* ]]
}

@test "dirty: ignored test inputs block, caches do not" {
	echo secret >.env.test
	mkdir -p fixtures src/__pycache__
	echo f >fixtures/a.json
	echo c >src/__pycache__/a.pyc
	run "$EVIDENCE" dirty --evidence .env.test --evidence fixtures/a.json --evidence src
	[ "$status" -eq 1 ]
	[[ "$output" == *"BLOCK !! .env.test"* ]]
	[[ "$output" == *"BLOCK !! fixtures/"* ]]
	[[ "$output" == *"INFO !! src/__pycache__/"* ]]
}

@test "stale: a committed change to a depends_on file marks both scopes Stale" {
	base="$(git rev-parse HEAD)"
	echo s >.env.test
	write_page "$base" "$base" "ignored_hashes: { .env.test: $(git hash-object .env.test) }"
	echo changed >>src/b.ts
	commit "change b" >/dev/null
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"STALE observed committed src/b.ts"* ]]
	[[ "$output" == *"STALE verified committed src/b.ts"* ]]
}

@test "stale: a pinned ignored file is current until its hash changes or it is deleted" {
	base="$(git rev-parse HEAD)"
	echo s >.env.test
	write_page "$base" "$base" "ignored_hashes: { .env.test: $(git hash-object .env.test) }"
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 0 ]

	echo t >.env.test
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"ignored-changed .env.test"* ]]

	rm .env.test
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"ignored-missing .env.test"* ]]
}

@test "stale: a file added to or removed from an ignored directory is Stale" {
	base="$(git rev-parse HEAD)"
	mkdir -p fixtures
	echo a >fixtures/a.json
	mkdir -p wiki/features
	printf -- '---\nsources: [src/a.ts]\ndepends_on: [fixtures/]\nchecked_at: %s\nignored_hashes: { %s }\n---\n' \
		"$base" "$("$EVIDENCE" hash fixtures)" >wiki/features/a.md
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 0 ]

	echo b >fixtures/b.json
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"ignored-unpinned fixtures/b.json"* ]]

	rm fixtures/a.json fixtures/b.json
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"ignored-missing fixtures/a.json"* ]]
}

@test "stale: block-style depends_on and ignored_hashes are read like flow style" {
	base="$(git rev-parse HEAD)"
	mkdir -p fixtures wiki/features
	echo a >fixtures/a.json
	{
		printf -- '---\nsources:\n  - src/a.ts\ndepends_on:\n  - src/b.ts\n  - fixtures/\nchecked_at: %s\nignored_hashes:\n' "$base"
		"$EVIDENCE" hash fixtures | sed 's/^/  /'
		printf -- '---\n'
	} >wiki/features/a.md
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 0 ]

	echo edit >>src/b.ts
	git commit -qam "edit b"
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"STALE observed committed src/b.ts"* ]]
}

@test "dirty and stale fail closed when git status fails" {
	base="$(git rev-parse HEAD)"
	write_page "$base" "$base"
	echo edit >>src/a.ts
	echo garbage >.git/index
	run "$EVIDENCE" dirty
	[ "$status" -eq 1 ]
	[[ "$output" == *"INCOMPLETE git-status-failed"* ]]
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 3 ]
	[[ "$output" == *"INCOMPLETE git-status-failed"* ]]
}

@test "stale: an uncommitted source edit is Stale, and an empty verified_at skips that scope" {
	base="$(git rev-parse HEAD)"
	write_page "$base" ""
	echo edit >>src/a.ts
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"STALE observed uncommitted src/a.ts"* ]]
	[[ "$output" != *"STALE verified"* ]]
}

@test "stale: a missing depends_on is reported as incomplete" {
	base="$(git rev-parse HEAD)"
	mkdir -p wiki/features
	printf -- '---\nsources: [src/a.ts]\nchecked_at: %s\n---\n' "$base" >wiki/features/a.md
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 3 ]
	[[ "$output" == *"INCOMPLETE depends_on missing"* ]]
}

@test "stale: single-quoted paths are decoded, and a path that exists nowhere is incomplete" {
	base="$(git rev-parse HEAD)"
	mkdir -p wiki/features
	printf -- "---\nsources: ['src/a.ts']\ndepends_on: []\nchecked_at: %s\n---\n" "$base" >wiki/features/a.md
	echo edit >>src/a.ts
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"STALE observed uncommitted src/a.ts"* ]]

	git checkout -q -- src/a.ts
	echo x >"src/it's.ts"
	echo x >"src/it''s.ts"
	commit "quoted names" >/dev/null
	base="$(git rev-parse HEAD)"
	printf -- "---\nsources: ['src/it''s.ts']\ndepends_on: []\nchecked_at: %s\n---\n" "$base" >wiki/features/a.md
	echo edit >>"src/it's.ts"
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 1 ]
	[[ "$output" == *"STALE observed uncommitted src/it's.ts"* ]]
	git checkout -q -- "src/it's.ts"

	printf -- "---\nsources: [src/typo.ts]\ndepends_on: []\nchecked_at: %s\n---\n" "$base" >wiki/features/a.md
	run "$EVIDENCE" stale wiki/features/a.md
	[ "$status" -eq 3 ]
	[[ "$output" == *"INCOMPLETE unknown-path src/typo.ts"* ]]
}

@test "range: lists a file changed and reverted inside the range" {
	start="$(git rev-parse HEAD)"
	echo tmp >src/tmp.ts
	commit "add tmp" >/dev/null
	git rm -q src/tmp.ts
	commit "remove tmp" >/dev/null
	run "$EVIDENCE" range --checkpoint "$start" "$start..HEAD"
	[[ "$output" == *"TOUCHED A	src/tmp.ts"* ]]
	[[ "$output" == *"TOUCHED D	src/tmp.ts"* ]]
	[[ "$output" == *"COVERS yes"* ]]
}

@test "range: a wiki-only gap after the checkpoint still covers" {
	checkpoint="$(git rev-parse HEAD)"
	mkdir -p wiki && echo w >wiki/p.md
	start="$(commit "wiki")"
	echo b >>src/a.ts
	commit "code 2" >/dev/null
	run "$EVIDENCE" range --checkpoint "$checkpoint" "$start..HEAD"
	[[ "$output" == *"COVERS yes"* ]]
}

@test "range: a gap with code is partial and lists the unsynced commit" {
	checkpoint="$(git rev-parse HEAD)"
	echo b >>src/a.ts
	start="$(commit "skipped code")"
	echo c >>src/a.ts
	commit "code 3" >/dev/null
	run "$EVIDENCE" range --checkpoint "$checkpoint" "$start..HEAD"
	[[ "$output" == *"COVERS no"* ]]
	[[ "$output" == *"REASON gap-has-code"* ]]
	[[ "$output" == *"skipped code"* ]]
}

@test "range: a backward range never covers" {
	checkpoint="$(git rev-parse HEAD)"
	mkdir -p wiki && echo w >wiki/p.md
	commit "wiki" >/dev/null
	echo b >>src/a.ts
	head="$(commit "code 2")"
	run "$EVIDENCE" range --checkpoint "$checkpoint" "$head..$checkpoint"
	[[ "$output" == *"COVERS no"* ]]
	[[ "$output" == *"REASON backward-range"* ]]
}

@test "checkpoint: ignores sync-partial entries" {
	mkdir -p wiki
	printf '# Log\n\n## [2026-11-30] init | aaa111 | 2 features\n## [2026-12-01] sync | aaa111..bbb222 | 1 pages\n## [2026-12-02] sync-partial | ccc333..ddd444 | 1 pages\n' >wiki/log.md
	run "$EVIDENCE" checkpoint
	[ "$status" -eq 0 ]
	[ "$output" = "bbb222" ]
}

@test "hash: expands an ignored directory to full hashes per file" {
	mkdir -p fixtures
	echo a >fixtures/a.json
	echo b >fixtures/b.json
	run "$EVIDENCE" hash fixtures
	[ "$status" -eq 0 ]
	[[ "$output" == *"fixtures/a.json: $(git hash-object fixtures/a.json)"* ]]
	[[ "$output" == *"fixtures/b.json: $(git hash-object fixtures/b.json)"* ]]
}
