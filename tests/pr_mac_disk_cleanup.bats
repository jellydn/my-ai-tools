#!/usr/bin/env bats

setup() {
	REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
	SURVEY="$REPO_ROOT/skills/mac-disk-cleanup/scripts/survey.sh"
	FAKE_HOME="$BATS_TEST_TMPDIR/home"
	FAKE_TMP="$BATS_TEST_TMPDIR/tmp"
	FAKE_BIN="$BATS_TEST_TMPDIR/bin"
	mkdir -p "$FAKE_HOME" "$FAKE_TMP" "$FAKE_BIN"
	# The survey reads running commands from ps; tests control that list.
	printf '#!/bin/sh\nprintf "%%s\\n" "${FAKE_PS:-}"\n' >"$FAKE_BIN/ps"
	chmod +x "$FAKE_BIN/ps"
}

fill() {
	mkdir -p "$1"
	dd if=/dev/zero of="$1/blob" bs=1024 count="$2" status=none
}

# GNU and BSD differ on relative dates (touch -d, date -d) and find -printf, so
# compute stamps with whichever date works and read metadata with Perl.
touch_days_ago() {
	touch -t "$(date -d "$1 days ago" +%Y%m%d%H%M 2>/dev/null || date -v-"$1"d +%Y%m%d%H%M)" "$2"
}

tree_state() {
	find "$FAKE_HOME" "$FAKE_TMP" | sort | perl -MTime::HiRes=lstat -ne 'chomp; my @s = lstat; print "$_ $s[7] $s[9]\n"'
}

run_survey() {
	run env HOME="$FAKE_HOME" TMPDIR="$FAKE_TMP" PATH="$FAKE_BIN:/usr/bin:/bin" "$SURVEY" "$@"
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

	run_survey --min-mb 0
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "build" {print $3 "\t" $4}' <<<"$output"
	[ "$output" = "$(printf '%s\t%s\n' \
		2026-03-04 "$src/app/target" \
		2026-03-04 "$src/app/web/node_modules" \
		2026-05-06 "$src/wt/.venv")" ]
}

@test "survey is read-only, counts only stale acx folders, and repeats its output" {
	export FAKE_PS="postgres -D $FAKE_TMP/acx-pgtest.Ab12"
	fill "$FAKE_TMP/acx-pgtest.Ab12" 16
	touch_days_ago 10 "$FAKE_TMP/acx-pgtest.Ab12"
	fill "$FAKE_TMP/acx-old" 64
	fill "$FAKE_TMP/acx-new" 64
	fill "$FAKE_TMP/node-compile-cache" 32
	touch_days_ago 10 "$FAKE_TMP/acx-old"
	fill "$FAKE_HOME/.npm/_npx" 128
	local before
	before=$(tree_state)

	run_survey
	[ "$status" -eq 0 ]
	# Free space is a live disk measurement; every other row must repeat.
	local first
	first=$(grep -v $'^free\t' <<<"$output")
	[[ "$first" == *$'tmp\t'*$'\t1 older than 3 days\t'"$FAKE_TMP/acx-*"* ]]
	[[ "$first" == *$'tmp\t'*$'\t1 in use\t'"$FAKE_TMP/acx-*"* ]]
	[[ "$first" == *$'\t-\t'"$FAKE_TMP/node-compile-cache"* ]]
	[[ "$first" == *$'cache\t'*$'\t-\t'"$FAKE_HOME/.npm/_npx"* ]]

	run_survey
	[ "$(grep -v $'^free\t' <<<"$output")" = "$first" ]
	[ "$(tree_state)" = "$before" ]
}

@test "survey sums small build folders, skips mise alias symlinks, and lists home only with --home" {
	local src="$FAKE_HOME/src" node="$FAKE_HOME/.local/share/mise/installs/node"
	mkdir -p "$src/app/.git"
	fill "$src/app/node_modules" 2048
	# The small folders sum to more than the listed one; the summary still comes last.
	fill "$src/app/packages/a/node_modules" 900
	fill "$src/app/packages/b/node_modules" 900
	fill "$src/app/packages/c/node_modules" 900
	fill "$node/26.15.1" 64
	ln -s 26.15.1 "$node/lts"
	fill "$FAKE_HOME/Library/Caches/big" 4096
	fill "$FAKE_HOME/Downloads" 128

	run_survey --min-mb 1
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "build" {print $3 "\t" $4}' <<<"$output"
	[ "${lines[0]#*$'\t'}" = "$src/app/node_modules" ]
	[ "${lines[1]}" = $'3 folders under 1 MB, not listed\t-' ]
	[ "${#lines[@]}" -eq 2 ]
	run_survey --min-mb 1
	run awk -F'\t' '$1 == "node" {print $4}' <<<"$output"
	[ "$output" = "$node/26.15.1" ]
	run_survey --min-mb 1
	run awk -F'\t' '$1 == "home"' <<<"$output"
	[ -z "$output" ]

	run_survey --home --min-mb 1
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "home" {print $4}' <<<"$output"
	[[ "$output" == *"$FAKE_HOME/Downloads"* ]]
	[[ "$output" != *"$FAKE_HOME/Library"* ]]
	[[ "$output" != *"$src"* ]]
}
