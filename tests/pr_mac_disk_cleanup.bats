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
	# Keep the host's Docker out: buildx writes its own state under ~/.docker.
	printf '#!/bin/sh\nexit 1\n' >"$FAKE_BIN/docker"
	chmod +x "$FAKE_BIN/ps" "$FAKE_BIN/docker"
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
	# Each row includes at least a 16 KB blob, so a broken sum shows as 0.
	run awk -F'\t' '$1 == "tmp" && $4 == "'"$FAKE_TMP/acx-*"'" && $2 >= 16 {print $3}' <<<"$first"
	[ "$output" = $'1 older than 3 days\n1 in use' ]
	[[ "$first" == *$'\t-\t'"$FAKE_TMP/node-compile-cache"* ]]
	[[ "$first" == *$'cache\t'*$'\t-\t'"$FAKE_HOME/.npm/_npx"* ]]

	run_survey
	[ "$(grep -v $'^free\t' <<<"$output")" = "$first" ]
	[ "$(tree_state)" = "$before" ]
	[ "${lines[-1]}" = $'end\t-\tcomplete\t-' ]
}

@test "survey prints both tmp rows with no acx folders, and keeps models out of the cache section" {
	fill "$FAKE_HOME/.cache/huggingface" 64
	fill "$FAKE_HOME/.local/state/amp-orbs" 64
	fill "$FAKE_HOME/Library/Application Support/Kiri" 64
	fill "$FAKE_HOME/.npm/_cacache" 64

	run_survey
	[ "$status" -eq 0 ]
	local first="$output"
	run awk -F'\t' '$1 == "tmp" {print $2 "\t" $3}' <<<"$first"
	[ "$output" = $'0\t0 older than 3 days\n0\t0 in use' ]
	run awk -F'\t' '$1 == "cache" || $1 == "large" {print $1 "\t" $4}' <<<"$first"
	[ "$output" = "$(printf '%s\t%s\n' \
		cache "$FAKE_HOME/.npm/_cacache" \
		large "$FAKE_HOME/.cache/huggingface" \
		large "$FAKE_HOME/.local/state/amp-orbs" \
		large "$FAKE_HOME/Library/Application Support/Kiri")" ]
}

@test "survey measures running non-default buildx builders and reports missing buildx" {
	# Builder lines start at column 1 and node lines are indented, as in buildx ls.
	cat >"$FAKE_BIN/docker" <<'DOCKER'
#!/bin/sh
echo "$*" >>"$DOCKER_LOG"
case "$1 $2" in
"system df") printf 'Build Cache\t0B\t0B\n' ;;
"buildx version") [ -z "$NO_BUILDX" ] || exit 1 ;;
"buildx ls")
	# buildx ls output from m1-mac and acx-mac: kiri and kiri-build share one
	# node, and orbstack and default cannot load. The reason goes to stderr.
	echo 'Cannot load builder orbstack: failed to connect to the docker API' >&2
	printf '%s\n' \
		'NAME/NODE         DRIVER/ENDPOINT    STATUS    BUILDKIT   PLATFORMS' \
		'kiri              docker-container' \
		' \_ kiri-build0    \_ kiri           running   v0.33.1    linux/arm64' \
		'kiri-build*       docker-container' \
		' \_ kiri-build0    \_ kiri           running   v0.33.1    linux/arm64' \
		'idle *            docker-container' \
		' \_ idle0         \_ unix:///var/run/docker.sock stopped' \
		'desktop           docker' \
		' \_ desktop       \_ desktop        running   v0.33.1    linux/arm64' \
		'orbstack                             error' \
		'default                              error' ;;
"buildx du") printf 'ID\tRECLAIMABLE\tSIZE\nabc\ttrue\t9.8GB\nReclaimable:\t9.1GB\nTotal:\t9.8GB\n' ;;
esac
DOCKER
	chmod +x "$FAKE_BIN/docker"
	export DOCKER_LOG="$BATS_TEST_TMPDIR/docker.log"

	run_survey
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "docker" {print $3 "\t" $4}' <<<"$output"
	[ "$output" = "$(printf '%s\t%s\n' \
		"size 0B, reclaimable 0B" "Build Cache" \
		"buildx builder, error: cannot load, not measured" "buildx:default" \
		"buildx docker-container builder, stopped, not measured" "buildx:idle" \
		"buildx docker-container builder, size 9.8GB, reclaimable 9.1GB" "buildx:kiri" \
		"same BuildKit node as buildx:kiri, not counted again" "buildx:kiri-build" \
		"buildx builder, error: failed to connect to the docker API, not measured" "buildx:orbstack")" ]
	# inspect and du start a stopped builder; the shared node is measured once.
	run grep -c '^buildx du' "$DOCKER_LOG"
	[ "$output" = 1 ]
	run grep -c '^buildx inspect' "$DOCKER_LOG"
	[ "$output" = 0 ]

	NO_BUILDX=1 run_survey
	[ "$status" -eq 0 ]
	run awk -F'\t' '$1 == "docker" && $4 == "buildx" {print $3}' <<<"$output"
	[ "$output" = "buildx missing: skip docker builder prune" ]

	# acx-mac: the plugin link pointed into an uninstalled OrbStack.app.
	local plugin="$FAKE_HOME/.docker/cli-plugins/docker-buildx"
	mkdir -p "$(dirname "$plugin")"
	ln -s /Applications/OrbStack.app/Contents/MacOS/xbin/docker-buildx "$plugin"
	NO_BUILDX=1 run_survey
	run awk -F'\t' '$1 == "docker" && $4 == "buildx" {print $3}' <<<"$output"
	[ "$output" = "buildx missing (broken link $plugin): skip docker builder prune" ]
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
