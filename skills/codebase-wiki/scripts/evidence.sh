#!/usr/bin/env bash
# Deterministic Git checks for the codebase-wiki skill.
# The agent decides what the evidence means; this script only answers
# questions that have one right answer.

set -euo pipefail

help_text() {
	cat <<'EOF'
Usage: evidence.sh <command> [args]

Deterministic Git checks for the codebase-wiki skill. Paths are
repository-relative, and every command runs from the repository root,
wherever you start it. The default wiki directory is "wiki".

  dirty [--wiki DIR] [--evidence PATH]...
      Is the working tree clean enough to attribute a test run to HEAD?
      Pass one --evidence for each sources and depends_on path of the page
      ("./src/", "src/.", and "src" are the same; ".." and absolute paths exit 2)
      and for each directory the test command reads. Run it before and after
      the tests, and inside the worktree too when the tests run in one.
      BLOCK <code> <path>   makes the tree dirty: a tracked change anywhere
                            (depends_on can be incomplete), or an untracked
                            (??) or ignored (!!) file inside an evidence path.
      INFO <code> <path>    listed, does not block: caches such as
                            __pycache__, and untracked or ignored files
                            outside the evidence paths. The wiki directory
                            is never checked.
      Exit 0 clean, 1 dirty. INCOMPLETE git-status-failed (exit 1) means
      the check could not run: treat the tree as dirty.

  stale <page.md>
      Which claims on a wiki page are Stale? Reads sources, depends_on,
      checked_at, verified_at, and ignored_hashes from the frontmatter.
      STALE observed <reason> <path>   claims that cite checked_at.
      STALE verified <reason> <path>   claims and scenario results that cite
                                       verified_at (skipped when it is empty).
      Reasons:
        committed          changed in a commit after the cited one
        uncommitted        tracked or untracked change in the working tree
        ignored-changed    hash differs from ignored_hashes
        ignored-missing    a file in ignored_hashes no longer exists
        ignored-unpinned   ignored file with no ignored_hashes entry, such as
                           a new file in an ignored depends_on directory
      INCOMPLETE <reason>   the check cannot be complete: depends_on missing
                            (nobody checked), no paths, a path that exists
                            nowhere (unknown-path) or uses ".." or "/"
                            (unsupported-path), an unknown commit, or a
                            failed git command (git-*-failed).
                            depends_on: [] means checked, nothing outside.
      Lists and maps can use flow style ([a, b], { path: hash }) or block
      style (one indented "- a" or "path: hash" line each); items can be
      plain, 'single-quoted' ('' is one apostrophe), or "double-quoted".
      Exit 0 current, 1 stale, 3 incomplete (no STALE line, but at least one
      INCOMPLETE line): do not call the page current.

  range [--wiki DIR] [--checkpoint SHA] <start>..<end>
      TOUCHED <status> <path>   every file that any commit in the range
                                touched, with renames and deletions, also
                                files changed and changed back.
      COVERS yes   the range covers every code change since the checkpoint:
                   <start> is the checkpoint or its ancestor, or the commits
                   from the checkpoint to <start> touch only the wiki.
                   Log "sync"; the checkpoint moves to <end>.
      COVERS no    followed by REASON backward-range (start is not an
                   ancestor of end), end-not-after-checkpoint, or
                   gap-has-code, and one UNSYNCED <sha> <subject> per code
                   commit left out. Log "sync-partial"; the checkpoint stays.
      The default checkpoint is the output of "checkpoint".

  checkpoint [--wiki DIR]
      The end SHA of the last init or sync entry in <wiki>/log.md.
      sync-partial entries do not count.

  hash <path>...
      "path: hash" lines (full git hash-object) for ignored_hashes. A
      directory expands to the ignored files inside it.

  help
      Print this text.
EOF
}

usage() {
	help_text >&2
	exit 2
}

# Ignored caches never count as test inputs.
readonly CACHE_DIRS="__pycache__ .pytest_cache .mypy_cache .ruff_cache .cache .turbo"

cd "$(git rev-parse --show-toplevel)"

# norm_path PATH: a canonical repository-relative path ("./src/", "src/.", "src//" -> "src").
# Fails for absolute paths and paths with "..", which git status never prints.
norm_path() {
	local part out="" parts=()
	# Not case: the CI image's Semgrep (1.182) cannot parse a one-line case with a /* pattern.
	[[ "$1" == /* ]] && return 1
	# read -a splits without pathname expansion, so "src/a*.json" stays literal.
	IFS=/ read -r -a parts <<<"$1"
	for part in ${parts[@]+"${parts[@]}"}; do
		case "$part" in
			"" | .) ;;
			..) return 1 ;;
			*) out="${out:+$out/}$part" ;;
		esac
	done
	printf '%s\n' "${out:-.}"
}

# within PATH ROOT: PATH is ROOT, is inside ROOT, or is a directory that
# contains ROOT (git collapses an untracked or ignored directory to one entry).
within() {
	local path="${1%/}" root="${2%/}"
	[ "$root" = "." ] || [ "$path" = "$root" ] || [ "${path#"$root"/}" != "$path" ] || [ "${root#"$path"/}" != "$root" ]
}

is_cache() {
	local path="$1" dir
	for dir in $CACHE_DIRS; do
		# Not case: Semgrep cannot parse a quoted variable in a case pattern.
		[[ "/$path/" == */"$dir"/* ]] && return 0
	done
	return 1
}

# status_entries [extra git status args] -- [pathspec]: one "XY<TAB>path" line
# per entry. Renames and copies report the new path.
status_entries() {
	local entry code path
	git status --porcelain=v1 -z --untracked-files=all "$@" | while IFS= read -r -d '' entry; do
		code="${entry:0:2}"
		path="${entry:3}"
		case "$code" in
			R* | C*) IFS= read -r -d '' _ || true ;;
		esac
		printf '%s\t%s\n' "$code" "$path"
	done
}

cmd_dirty() {
	local wiki="wiki" evidence=() code path e blocked=0 hit
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--wiki) wiki="${2:?--wiki needs a directory}"; shift 2 ;;
			--evidence)
				e="$(norm_path "${2:?--evidence needs a path}")" || { echo "Unsupported path: $2" >&2; exit 2; }
				evidence+=("$e")
				shift 2
				;;
			*) usage ;;
		esac
	done
	local entries
	if ! entries="$(status_entries --ignored=matching -- ':/' ":(top,exclude)${wiki%/}")"; then
		echo "INCOMPLETE git-status-failed"
		return 1
	fi
	while IFS=$'\t' read -r code path; do
		[ -n "$path" ] || continue
		hit=0
		for e in ${evidence[@]+"${evidence[@]}"}; do
			if within "$path" "$e"; then hit=1; break; fi
		done
		case "$code" in
			'??') [ "$hit" = 1 ] && { echo "BLOCK $code $path"; blocked=1; } || echo "INFO $code $path" ;;
			'!!')
				if [ "$hit" = 1 ] && ! is_cache "$path"; then
					echo "BLOCK $code $path"
					blocked=1
				else
					echo "INFO $code $path"
				fi
				;;
			*) echo "BLOCK $code $path"; blocked=1 ;;
		esac
	done <<<"$entries"
	return "$blocked"
}

# frontmatter_value FILE KEY: the value of KEY in the YAML frontmatter,
# without comments. A block-style value (indented "- item" or "path: hash"
# lines under the key) is joined with commas, like the flow style.
frontmatter_value() {
	awk -v key="$2" '
		function clean(s) {
			sub(/(^|[[:space:]]+)#.*$/, "", s)
			gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
			return s
		}
		NR > 1 && block {
			if ($0 ~ /^[[:space:]]/) {
				line = clean($0)
				sub(/^-[[:space:]]+/, "", line)
				if (line != "") value = value (value == "" ? "" : ", ") line
				next
			}
			block = 0
		}
		NR == 1 && $0 != "---" { exit }
		NR > 1 && $0 == "---" { exit }
		NR > 1 && !found && index($0, key ":") == 1 {
			value = clean(substr($0, length(key) + 2))
			found = 1
			block = (value == "")
		}
		END { if (found) print value; exit found ? 0 : 1 }
	' "$1"
}

# list_items "[a, b]": one item per line.
list_items() {
	local value="$1"
	# Single quotes: Semgrep cannot parse a bare ] here, and SkillSpector cannot parse "]".
	value="${value#'['}"
	value="${value%']'}"
	printf '%s\n' "$value" | tr ',' '\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' \
		-e "/^'.*'\$/{s/^'//;s/'\$//;s/''/'/g;}" -e '/^".*"$/{s/^"//;s/"$//;}' | sed '/^$/d'
}

# map_items "{ a: h, b: h }": one "path<TAB>hash" line per entry.
map_items() {
	local value="$1"
	value="${value#\{}"
	value="${value%\}}"
	printf '%s\n' "$value" | tr ',' '\n' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | sed '/^$/d' |
		sed -E "s/^[\"']?([^\"':]+)[\"']?[[:space:]]*:[[:space:]]*[\"']?([^\"']*)[\"']?\$/\1\t\2/"
}

ignored_files_in() {
	git ls-files --others --ignored --exclude-standard -- "$1"
}

cmd_stale() {
	local page="${1:-}"
	[ -f "$page" ] || usage
	local sources depends hashes checked verified paths=() stale=0 incomplete=0 p q
	sources="$(frontmatter_value "$page" sources || true)"
	checked="$(frontmatter_value "$page" checked_at || true)"
	verified="$(frontmatter_value "$page" verified_at || true)"
	hashes="$(frontmatter_value "$page" ignored_hashes || true)"
	if depends="$(frontmatter_value "$page" depends_on)"; then :; else
		depends=""
		echo "INCOMPLETE depends_on missing"
		incomplete=1
	fi
	while IFS= read -r p; do
		[ -n "$p" ] || continue
		if ! q="$(norm_path "$p")"; then
			echo "INCOMPLETE unsupported-path $p"
			incomplete=1
		# A path that exists nowhere is a typo or a quoting the parser does not
		# decode; git would match nothing and report the page as current.
		# The checks avoid "! { ...; }", which the CI image's Semgrep (1.182) cannot parse.
		elif [ ! -e "$q" ] && ! git cat-file -e "HEAD:$q" 2>/dev/null &&
			{ [ -z "$checked" ] || ! git cat-file -e "$checked:$q" 2>/dev/null; } &&
			{ [ -z "$verified" ] || ! git cat-file -e "$verified:$q" 2>/dev/null; }; then
			echo "INCOMPLETE unknown-path $p"
			incomplete=1
		else
			paths+=("$q")
		fi
	done < <(list_items "$sources"; list_items "$depends")
	if [ "${#paths[@]}" -eq 0 ]; then
		echo "INCOMPLETE no sources or depends_on"
		return 3
	fi

	# Uncommitted and ignored state does not depend on the commit, so check it once.
	local code path hashed_path hash current pinned entries files ignored_report=()
	pinned="$(map_items "$hashes")"
	if ! entries="$(status_entries --ignored=matching -- "${paths[@]}")"; then
		echo "INCOMPLETE git-status-failed"
		return 3
	fi
	while IFS=$'\t' read -r code path; do
		[ -n "$path" ] || continue
		case "$code" in
			'!!')
				if ! files="$(ignored_files_in "$path")"; then
					echo "INCOMPLETE git-ls-files-failed $path"
					return 3
				fi
				while IFS= read -r f; do
					[ -n "$f" ] || continue
					if ! printf '%s\n' "$pinned" | cut -f1 | grep -qxF -- "$f"; then
						ignored_report+=("ignored-unpinned $f")
					fi
				done <<<"$files"
				;;
			*) ignored_report+=("uncommitted $path") ;;
		esac
	done <<<"$entries"
	while IFS=$'\t' read -r hashed_path hash; do
		[ -n "$hashed_path" ] || continue
		if [ ! -e "$hashed_path" ]; then
			ignored_report+=("ignored-missing $hashed_path")
		else
			current="$(git hash-object -- "$hashed_path")"
			[ "$current" = "$hash" ] || ignored_report+=("ignored-changed $hashed_path")
		fi
	done <<<"$pinned"

	local scope sha line changed
	for scope in observed verified; do
		if [ "$scope" = observed ]; then sha="$checked"; else sha="$verified"; fi
		[ -n "$sha" ] || continue
		if ! git rev-parse --verify --quiet "$sha^{commit}" >/dev/null; then
			echo "INCOMPLETE $scope unknown-commit $sha"
			incomplete=1
			continue
		fi
		if ! changed="$(git diff --name-only "$sha" HEAD -- "${paths[@]}")"; then
			echo "INCOMPLETE $scope git-diff-failed"
			incomplete=1
			continue
		fi
		while IFS= read -r path; do
			[ -n "$path" ] && { echo "STALE $scope committed $path"; stale=1; }
		done <<<"$changed"
		for line in ${ignored_report[@]+"${ignored_report[@]}"}; do
			echo "STALE $scope $line"
			stale=1
		done
	done
	[ "$stale" = 0 ] || return 1
	[ "$incomplete" = 0 ] || return 3
	return 0
}

cmd_checkpoint() {
	local wiki="wiki" entry range
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--wiki) wiki="${2:?--wiki needs a directory}"; shift 2 ;;
			*) usage ;;
		esac
	done
	[ -f "${wiki%/}/log.md" ] || { echo "No ${wiki%/}/log.md" >&2; exit 2; }
	entry="$(grep -E '^## \[[^]]*\] (init|sync) \|' "${wiki%/}/log.md" | tail -n 1 || true)"
	[ -n "$entry" ] || { echo "No init or sync entry in ${wiki%/}/log.md" >&2; exit 2; }
	range="$(printf '%s\n' "$entry" | awk -F'|' '{ gsub(/[[:space:]]/, "", $2); print $2 }')"
	echo "${range##*..}"
}

cmd_range() {
	local wiki="wiki" checkpoint="" spec="" start end covers=no
	while [ "$#" -gt 0 ]; do
		case "$1" in
			--wiki) wiki="${2:?--wiki needs a directory}"; shift 2 ;;
			--checkpoint) checkpoint="${2:?--checkpoint needs a SHA}"; shift 2 ;;
			*..*) spec="$1"; shift ;;
			*) usage ;;
		esac
	done
	[ -n "$spec" ] || usage
	start="${spec%%..*}"
	end="${spec#*..}"
	[ -n "$checkpoint" ] || checkpoint="$(cmd_checkpoint --wiki "$wiki")"

	git log -m --name-status --format= "$start..$end" | sed '/^$/d' | sort -u | sed 's/^/TOUCHED /'

	local reason=""
	if ! git merge-base --is-ancestor "$start" "$end"; then
		reason="backward-range"
	elif ! git merge-base --is-ancestor "$checkpoint" "$end"; then
		reason="end-not-after-checkpoint"
	elif git merge-base --is-ancestor "$start" "$checkpoint"; then
		covers=yes
	elif git merge-base --is-ancestor "$checkpoint" "$start" &&
		[ -z "$(git log -m --format= --name-only "$checkpoint..$start" -- ':/' ":(top,exclude)${wiki%/}")" ]; then
		covers=yes # the commits before the range touch only the wiki
	else
		reason="gap-has-code"
	fi
	echo "COVERS $covers"
	if [ "$covers" = no ]; then
		echo "REASON $reason"
		# Code commits after the checkpoint that this range leaves out.
		git log --format='UNSYNCED %h %s' "$start" "^$checkpoint" -- ':/' ":(top,exclude)${wiki%/}"
		[ "$reason" = gap-has-code ] || git log --format='UNSYNCED %h %s' "$end" "^$checkpoint" "^$start" -- ':/' ":(top,exclude)${wiki%/}"
	fi
	return 0
}

cmd_hash() {
	[ "$#" -gt 0 ] || usage
	local p f
	for p in "$@"; do
		if [ -d "$p" ]; then
			while IFS= read -r f; do
				[ -n "$f" ] && echo "$f: $(git hash-object -- "$f")"
			done < <(ignored_files_in "$p")
		elif [ -f "$p" ]; then
			echo "$p: $(git hash-object -- "$p")"
		else
			echo "Not found: $p" >&2
			exit 2
		fi
	done
}

command="${1:-}"
[ -n "$command" ] || usage
shift
case "$command" in
	help | -h | --help) help_text ;;
	dirty) cmd_dirty "$@" ;;
	stale) cmd_stale "$@" ;;
	range) cmd_range "$@" ;;
	checkpoint) cmd_checkpoint "$@" ;;
	hash) cmd_hash "$@" ;;
	*) usage ;;
esac
