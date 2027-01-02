#!/usr/bin/env bash
# Read-only disk survey for the mac-disk-cleanup skill. It deletes nothing.
# Each row is tab-separated (section, size_kb, detail, path). Sections come in
# a fixed order and rows are sorted by size, then path, so two runs on an
# unchanged disk print the same rows.

set -euo pipefail
export LC_ALL=C

usage() {
	cat <<'EOF'
Usage: survey.sh [--home] [--min-mb N] [ROOT...]

Read-only disk survey for mac-disk-cleanup. ROOTs are scanned for Rust
target/, node_modules, and .venv folders (default: $HOME/src $HOME/Projects).

  --home      also list the 25 largest entries in $HOME (slow: it runs du on
              the whole home folder). Skips ~/Library and the ROOTs; the
              large section measures known large folders in ~/Library.
  --min-mb N  list build folders of at least N MB (default 50). Smaller
              folders are summed into one row.

Rows: section<TAB>size_kb<TAB>detail<TAB>path
  free    free KB on the data volume
  cache   rebuildable caches (Phase 1 candidates)
  large   known large folders: models, emulator images, VM disks, orb
          snapshots (Phase 2 candidates: ask first)
  tmp     acx-* test folders older than 3 days, in two rows: stale, and in use
          (named in a running command, such as postgres -D); compile caches
  docker  docker system df (detail holds Docker's own sizes), and buildx
          builders that docker system df does not count
  node    installed mise Node versions (alias symlinks skipped)
  home    with --home: the 25 largest entries in $HOME, without ~/Library and
          the ROOTs (the build section measures the ROOTs)
  build   build output; detail is the last Git activity date (UTC)
  end     always the last row; if it is missing, the survey was cut off

Sizes come from du. On APFS, du counts cloned files in full, so node_modules
sizes (pnpm clones files from its store) are upper bounds: deleting a folder
can free much less than its row shows. Measure the result with df.
EOF
}

with_home=false
min_mb=50
while [ $# -gt 0 ]; do
	case "$1" in
	-h | --help)
		usage
		exit 0
		;;
	--home) with_home=true ;;
	--min-mb)
		if [ $# -lt 2 ] || ! [[ "$2" =~ ^[0-9]+$ ]]; then
			echo "survey.sh: --min-mb needs a whole number of MB" >&2
			exit 2
		fi
		min_mb=$2
		shift
		;;
	-*)
		echo "survey.sh: unknown option $1" >&2
		exit 2
		;;
	*) break ;;
	esac
	shift
done
roots=("$@")
[ "${#roots[@]}" -gt 0 ] || roots=("$HOME/src" "$HOME/Projects")

if stat -c %Y / >/dev/null 2>&1; then
	mtime() { stat -c %Y "$1"; }
else
	mtime() { stat -f %m "$1"; }
fi
if date -u -d @0 +%F >/dev/null 2>&1; then
	day() { date -u -d "@$1" +%F; }
else
	day() { date -u -r "$1" +%F; }
fi

# du exits 1 on unreadable (protected) files but still prints a total.
size_kb() {
	local kb
	kb=$(du -sk "$1" 2>/dev/null | cut -f1) || true
	echo "${kb:-0}"
}

row() { printf '%s\t%s\t%s\t%s\n' "$@"; }
by_size() { sort -t $'\t' -k2,2nr -k4,4; }

# Folder times change for many reasons; the checkout's Git metadata shows when
# someone last worked in it. Worktrees point to their Git folder with a file.
last_used() {
	local dir="$1" git newest=0 f t
	while [ "$dir" != / ] && [ ! -e "$dir/.git" ]; do dir=$(dirname "$dir"); done
	git="$dir/.git"
	if [ -f "$git" ]; then
		git=$(sed -n 's/^gitdir: //p' "$git")
		[[ "$git" == /* ]] || git="$dir/$git" # not case: the CI image's Semgrep (1.182) cannot parse it
	fi
	for f in "$git/index" "$git/HEAD" "$git/logs/HEAD"; do
		[ -e "$f" ] || continue
		t=$(mtime "$f")
		if [ "$t" -gt "$newest" ]; then newest=$t; fi
	done
	if [ "$newest" -eq 0 ]; then newest=$(mtime "$1"); fi
	day "$newest"
}

CACHES=(
	"$HOME/.npm/_cacache" "$HOME/.npm/_npx"
	"$HOME/Library/pnpm" "$HOME/.local/share/pnpm" "$HOME/Library/Caches/pnpm"
	"$HOME/.bun/install/cache" "$HOME/Library/Caches/Yarn" "$HOME/.yarn/berry/cache"
	"$HOME/Library/Caches/Homebrew" "$HOME/Library/Caches/pip"
	"$HOME/.cache/uv" "$HOME/Library/Caches/uv"
	"$HOME/.cargo/registry" "$HOME/.cargo/git"
	"$HOME/Library/Developer/Xcode/DerivedData" "$HOME/Library/Developer/CoreSimulator"
)
# Slow or impossible to get back, and live processes often use them.
LARGE=(
	"$HOME/.cache/huggingface" "$HOME/.ollama/models" "$HOME/.android/avd"
	"$HOME/.local/state/amp-orbs" "$HOME/Library/Application Support/Kiri"
	"$HOME/.orbstack" "$HOME/.colima" "$HOME/Library/Caches/ms-playwright"
)

printf '# section\tsize_kb\tdetail\tpath\n'

data=/System/Volumes/Data
[ -d "$data" ] || data=/
row free "$(df -k "$data" | awk 'NR==2 {print $4}')" - "$data"

for d in "${CACHES[@]}"; do
	if [ -e "$d" ]; then row cache "$(size_kb "$d")" - "$d"; fi
done | by_size

for d in "${LARGE[@]}"; do
	if [ -e "$d" ]; then row large "$(size_kb "$d")" - "$d"; fi
done | by_size

tmp="${TMPDIR:-/tmp}"
tmp="${tmp%/}"
# lsof misses data folders of running servers such as postgres -D, so a
# folder whose name appears in any running command counts as in use.
commands=$(ps axo args 2>/dev/null) || true
old=$(find "$tmp" -mindepth 1 -maxdepth 1 -name 'acx-*' -mtime +3 2>/dev/null | sort) || true
stale=() in_use=()
while IFS= read -r d; do
	[ -n "$d" ] || continue
	if grep -qF -- "$(basename "$d")" <<<"$commands"; then in_use+=("$d"); else stale+=("$d"); fi
done <<<"$old"
# Both rows always print, so a missing row means the survey failed. Each folder
# is measured alone, because du with no folders would measure the cwd.
tmp_row() {
	local label="$1" kb=0 d
	shift
	for d in "$@"; do kb=$((kb + $(size_kb "$d"))); done
	row tmp "$kb" "$# $label" "$tmp/acx-*"
}
tmp_row "older than 3 days" ${stale[@]+"${stale[@]}"}
tmp_row "in use" ${in_use[@]+"${in_use[@]}"}
for d in "$tmp"/node-compile-cache "$tmp"/tsx-cache*; do
	if [ -e "$d" ]; then row tmp "$(size_kb "$d")" - "$d"; fi
done | by_size

if command -v docker >/dev/null 2>&1; then
	# docker system df counts only the default builder's cache. Builders with
	# another driver, such as docker-container, keep their own cache.
	# buildx updates its own state files in ~/.docker/buildx; no data changes.
	has_buildx=true
	docker buildx version >/dev/null 2>&1 || has_buildx=false
	# Any buildx ls or inspect call can start a stopped builder: on Kiri, it
	# queries the default builder, and Kiri then starts its BuildKit
	# container. So read builders from buildx's own files, in buildx's lookup
	# order, and each node's state from docker ps, which starts nothing. Neither
	# needs buildx, so a paused builder is found even when buildx is missing.
	buildx_dir=${BUILDX_CONFIG:-${DOCKER_CONFIG:+$DOCKER_CONFIG/buildx}}
	builders=$({
		for f in "${buildx_dir:-$HOME/.docker/buildx}"/instances/*; do
			[ -f "$f" ] || continue
			name=$(basename "$f")
			json=$(tr -d '\n' <"$f")
			driver=$(grep -o '"Driver": *"[^"]*"' <<<"$json" | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/') || true
			[[ "$driver" =~ ^(docker-container|kubernetes|remote|cloud)$ ]] || continue
			if [ "$driver" != docker-container ]; then
				# These drivers run BuildKit where docker ps cannot see it.
				printf '%s\t%s\t-/%s\tstate not checked\n' "$name" "$driver" "$name"
				continue
			fi
			nodes=${json#*\"Nodes\":}
			state="" key=""
			# du works on every node, so the builder is paused if any node is
			# paused, and running only if every node is running.
			while IFS=$'\t' read -r node endpoint; do
				case "$endpoint" in
				*://*) target=(-H "$endpoint") ;;
				*) target=(--context "$endpoint") ;;
				esac
				# Kiri reports a paused container as running, with "(Paused)" in
				# its status, and buildx du unpauses it.
				s=$(docker "${target[@]}" ps -a --filter "name=^buildx_buildkit_$node\$" --format '{{.State}} {{.Status}}' </dev/null 2>/dev/null | head -n 1) || true
				case "$s" in
				*"(Paused)"* | paused*) s=paused ;;
				running*) s=running ;;
				exited* | created*) s=stopped ;;
				*) s="no container" ;;
				esac
				key+="$endpoint/$node,"
				case "$state" in
				paused) ;;
				"" | running) state=$s ;;
				*) if [ "$s" = paused ]; then state=paused; fi ;;
				esac
			done < <(paste <(grep -o '"Name": *"[^"]*"' <<<"$nodes" | sed 's/.*"\([^"]*\)"$/\1/') \
				<(grep -o '"Endpoint": *"[^"]*"' <<<"$nodes" | sed 's/.*"\([^"]*\)"$/\1/'))
			printf '%s\t%s\t%s\t%s\n' "$name" "$driver" "${key%,}" "${state:-no container}"
		done
		# buildx ls shows a builder for each Docker context, and an error for a
		# context whose socket is gone, such as after an uninstall.
		docker context ls --format '{{.Name}}\t{{.DockerEndpoint}}' 2>/dev/null |
			while IFS=$'\t' read -r context endpoint; do
				socket=${endpoint#unix://}
				if [ "$socket" != "$endpoint" ] && [ ! -e "$socket" ]; then
					printf '%s\terror\t-\tDocker socket %s is missing\n' "$context" "$socket"
				fi
			done || true
	} | sort)
	# On Kiri, docker system df resumes a paused BuildKit container, so read
	# the builder states first and leave docker system df out if one is paused.
	paused=$(awk -F'\t' '$4 == "paused" {print $1}' <<<"$builders" | paste -sd, -)
	if [ -n "$paused" ]; then
		row docker - "docker system df not run: it resumes paused buildx builder $paused on Kiri" "system df"
	else
		docker system df --format '{{.Type}}\t{{.Size}}\t{{.Reclaimable}}' 2>/dev/null |
			while IFS=$'\t' read -r type size reclaimable; do
				row docker - "size $size, reclaimable $reclaimable" "$type"
			done || true
	fi
	if ! $has_buildx; then
		# An uninstalled Docker app (such as OrbStack) can leave this link behind.
		plugin="$HOME/.docker/cli-plugins/docker-buildx"
		if [ -L "$plugin" ] && [ ! -e "$plugin" ]; then
			row docker - "buildx missing (broken link $plugin): skip docker builder prune" buildx
		else
			row docker - "buildx missing: skip docker builder prune" buildx
		fi
	else
		seen=""
		while IFS=$'\t' read -r name driver node status; do
			[ -n "$name" ] || continue
			# Do not prune a builder that cannot load; its cause needs the user.
			if [ "$driver" = error ]; then
				row docker - "buildx builder, error: $status, not measured" "buildx:$name"
				continue
			fi
			# Two builders can share one BuildKit node; count it once.
			first=$(awk -F'\t' -v k="$node" '$1 == k {print $2}' <<<"$seen")
			if [ -n "$first" ]; then
				row docker - "same BuildKit node as buildx:$first, not counted again" "buildx:$name"
				continue
			fi
			seen+="$node"$'\t'"$name"$'\n'
			if [ "$status" != running ]; then
				row docker - "buildx $driver builder, $status, not measured" "buildx:$name"
				continue
			fi
			du_out=$(docker buildx du --builder "$name" </dev/null 2>/dev/null) || true
			total=$(awk '$1 == "Total:" {print $2}' <<<"$du_out")
			reclaimable=$(awk '$1 == "Reclaimable:" {print $2}' <<<"$du_out")
			row docker - "buildx $driver builder, size ${total:-?}, reclaimable ${reclaimable:-?}" "buildx:$name"
		done <<<"$builders"
	fi
fi

for d in "$HOME"/.local/share/mise/installs/node/*; do
	# mise aliases such as lts and latest are symlinks to real versions.
	[ -L "$d" ] && continue
	if [ -d "$d" ]; then row node "$(size_kb "$d")" - "$d"; fi
done | by_size

if $with_home; then
	find "$HOME" -mindepth 1 -maxdepth 1 -print 2>/dev/null | sort | while IFS= read -r d; do
		[ "$d" = "$HOME/Library" ] && continue
		for root in "${roots[@]}"; do [ "$d" = "${root%/}" ] && continue 2; done
		row home "$(size_kb "$d")" - "$d"
	done | by_size | head -n 25 || true
fi

build=$(for root in "${roots[@]}"; do
	[ -d "$root" ] || continue
	find "$root" -maxdepth 6 -type d \( -name .git -prune -o \
		\( -name node_modules -o -name target -o -name .venv \) -prune -print \) 2>/dev/null || true
done | sort -u | while IFS= read -r d; do
	parent=$(dirname "$d")
	# A folder named target is build output only in a Cargo project.
	if [ "$(basename "$d")" = target ] && [ ! -f "$d/CACHEDIR.TAG" ] && [ ! -f "$parent/Cargo.toml" ]; then
		continue
	fi
	kb=$(size_kb "$d")
	# Nested workspace node_modules are often tiny; keep the list readable.
	if [ "$kb" -lt $((min_mb * 1024)) ]; then
		printf 'small\t%s\n' "$kb"
		continue
	fi
	row build "$kb" "$(last_used "$parent")" "$d"
done)
awk -F'\t' '$1 != "small" && NF' <<<"$build" | by_size
# The summary goes after the sorted rows, so it is always the last build row.
awk -F'\t' -v min="$min_mb" '
	$1 == "small" { n++; s += $2 }
	END { if (n) printf "build\t%d\t%d folders under %d MB, not listed\t-\n", s, n, min }
' <<<"$build"
# A shell that ends a background job cuts the output off without an error.
row end - complete -
