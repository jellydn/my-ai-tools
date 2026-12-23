#!/usr/bin/env bats

setup() {
	REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
	SURVEY="$REPO_ROOT/skills/mac-disk-cleanup/scripts/survey.sh"
	FAKE_HOME="$BATS_TEST_TMPDIR/home"
	FAKE_TMP="$BATS_TEST_TMPDIR/tmp"
	mkdir -p "$FAKE_HOME" "$FAKE_TMP"
}

fill() {
	mkdir -p "$1"
	dd if=/dev/zero of="$1/blob" bs=1024 count="$2" status=none
}

run_survey() {
	run env HOME="$FAKE_HOME" TMPDIR="$FAKE_TMP" PATH="/usr/bin:/bin" "$SURVEY" "$@"
}

@test "survey dates build output by Git activity, follows worktrees, and skips non-Cargo targets" {
	local src="$FAKE_HOME/src"
	mkdir -p "$src/app/.git" "$src/notes" "$FAKE_HOME/gitdirs/wt"
	touch "$src/app/Cargo.toml"
	fill "$src/app/target" 2048
	fill "$src/app/web/node_modules" 1024
	fill "$src/notes/target" 4096
	fill "$src/wt/.venv" 512
	printf 'gitdir: %s\n' "$FAKE_HOME/gitdirs/wt" >"$src/wt/.git"
	touch -d '2026-01-01T10:00:00Z' "$src/app/.git/HEAD"
	touch -d '2026-03-04T10:00:00Z' "$src/app/.git/index"
	touch -d '2026-05-06T10:00:00Z' "$FAKE_HOME/gitdirs/wt/HEAD"

	run_survey
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "build" {print $3 "\t" $4}' <<<"$output"
	[ "$output" = "$(printf '%s\t%s\n' \
		2026-03-04 "$src/app/target" \
		2026-03-04 "$src/app/web/node_modules" \
		2026-05-06 "$src/wt/.venv")" ]
}

@test "survey is read-only, counts only stale acx folders, and repeats its output" {
	fill "$FAKE_TMP/acx-old" 64
	fill "$FAKE_TMP/acx-new" 64
	fill "$FAKE_TMP/node-compile-cache" 32
	touch -d '10 days ago' "$FAKE_TMP/acx-old"
	fill "$FAKE_HOME/.npm/_npx" 128
	local before
	before=$(find "$FAKE_HOME" "$FAKE_TMP" -printf '%p %s %T@\n' | sort)

	run_survey
	[ "$status" -eq 0 ]
	# Free space is a live disk measurement; every other row must repeat.
	local first
	first=$(grep -v $'^free\t' <<<"$output")
	[[ "$first" == *$'tmp\t'*$'\t1 older than 3 days\t'"$FAKE_TMP/acx-*"* ]]
	[[ "$first" == *$'\t-\t'"$FAKE_TMP/node-compile-cache"* ]]
	[[ "$first" == *$'cache\t'*$'\t-\t'"$FAKE_HOME/.npm/_npx"* ]]

	run_survey
	[ "$(grep -v $'^free\t' <<<"$output")" = "$first" ]
	[ "$(find "$FAKE_HOME" "$FAKE_TMP" -printf '%p %s %T@\n' | sort)" = "$before" ]
}
