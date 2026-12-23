#!/usr/bin/env bash
# Read-only disk survey for the mac-disk-cleanup skill. It deletes nothing.
# Each row is tab-separated (section, size_kb, detail, path). Sections come in
# a fixed order and rows are sorted by size, then path, so two runs on an
# unchanged disk print the same rows.

set -euo pipefail
export LC_ALL=C

case "${1:-}" in
-h | --help)
	cat <<'EOF'
Usage: survey.sh [ROOT...]

Read-only disk survey for mac-disk-cleanup. ROOTs are scanned for Rust
target/, node_modules, and .venv folders (default: $HOME/src $HOME/Projects).

Rows: section<TAB>size_kb<TAB>detail<TAB>path
  free    free KB on the data volume
  cache   rebuildable caches (Phase 1 candidates)
  tmp     stale acx-* test folders and compile caches in $TMPDIR
  docker  docker system df (detail holds Docker's own sizes)
  node    installed mise Node versions
  home    the 25 largest entries in $HOME
  build   build output; detail is the last Git activity date (UTC)
EOF
	exit 0
	;;
esac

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
		case "$git" in /*) ;; *) git="$dir/$git" ;; esac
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
	"$HOME/Library/Caches/ms-playwright" "$HOME/.cache/huggingface" "$HOME/.android/avd"
)

printf '# section\tsize_kb\tdetail\tpath\n'

data=/System/Volumes/Data
[ -d "$data" ] || data=/
row free "$(df -k "$data" | awk 'NR==2 {print $4}')" - "$data"

for d in "${CACHES[@]}"; do
	if [ -e "$d" ]; then row cache "$(size_kb "$d")" - "$d"; fi
done | by_size

tmp="${TMPDIR:-/tmp}"
tmp="${tmp%/}"
stale=$(find "$tmp" -mindepth 1 -maxdepth 1 -name 'acx-*' -mtime +3 2>/dev/null | sort) || true
if [ -n "$stale" ]; then
	kb=$(printf '%s\n' "$stale" | tr '\n' '\0' | xargs -0 du -sk 2>/dev/null | awk '{s += $1} END {print s + 0}') || true
	row tmp "$kb" "$(printf '%s\n' "$stale" | wc -l | tr -d ' ') older than 3 days" "$tmp/acx-*"
fi
for d in "$tmp"/node-compile-cache "$tmp"/tsx-cache*; do
	if [ -e "$d" ]; then row tmp "$(size_kb "$d")" - "$d"; fi
done | by_size

if command -v docker >/dev/null 2>&1; then
	docker system df --format '{{.Type}}\t{{.Size}}\t{{.Reclaimable}}' 2>/dev/null |
		while IFS=$'\t' read -r type size reclaimable; do
			row docker - "size $size, reclaimable $reclaimable" "$type"
		done || true
fi

for d in "$HOME"/.local/share/mise/installs/node/*; do
	if [ -d "$d" ]; then row node "$(size_kb "$d")" - "$d"; fi
done | by_size

find "$HOME" -mindepth 1 -maxdepth 1 -print0 2>/dev/null |
	xargs -0 du -sk 2>/dev/null |
	awk -F'\t' '{printf "home\t%s\t-\t%s\n", $1, $2}' | by_size | head -n 25 || true

roots=("$@")
[ "${#roots[@]}" -gt 0 ] || roots=("$HOME/src" "$HOME/Projects")
for root in "${roots[@]}"; do
	[ -d "$root" ] || continue
	find "$root" -maxdepth 6 -type d \( -name .git -prune -o \
		\( -name node_modules -o -name target -o -name .venv \) -prune -print \) 2>/dev/null || true
done | sort -u | while IFS= read -r d; do
	parent=$(dirname "$d")
	# A folder named target is build output only in a Cargo project.
	if [ "$(basename "$d")" = target ] && [ ! -f "$d/CACHEDIR.TAG" ] && [ ! -f "$parent/Cargo.toml" ]; then
		continue
	fi
	row build "$(size_kb "$d")" "$(last_used "$parent")" "$d"
done | by_size
