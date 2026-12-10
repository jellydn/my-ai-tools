#!/usr/bin/env bash
# Single entry point for shell checks: bash -n, shellcheck -S warning, and the AGENTS.md conventions.
# Usage: scripts/check-conventions.sh [repo-root]   (exits 1 on any violation)
# Silence a deliberate exception by ending the line with: # conventions-ok: <reason>
set -uo pipefail
cd "${1:-$(dirname "${BASH_SOURCE[0]}")/..}" || exit 2

shopt -s nullglob
shell_files=()
for f in cli.sh generate.sh install.sh lib/*.sh scripts/*.sh; do
	[ -f "$f" ] && shell_files+=("$f")
done
failed=0

report() { # report <rule> <matches>
	[ -z "$2" ] && return 0
	printf 'FAIL: %s\n%s\n\n' "$1" "$2"
	failed=1
}

allowed() { grep -v 'conventions-ok'; }

# Syntax and shellcheck also cover hook and skill scripts; the convention rules below target the installer.
shopt -s globstar
lint_files=("${shell_files[@]}")
for f in configs/**/*.sh skills/**/*.sh; do
	[[ "$f" == *node_modules* ]] || lint_files+=("$f")
done

for f in "${lint_files[@]}"; do
	report "bash -n syntax error" "$(bash -n "$f" 2>&1)"
done

# SC1090 only says shellcheck cannot follow a runtime `. "$var"`; Orca exports hooks that do this on purpose.
if command -v shellcheck >/dev/null 2>&1; then
	report "shellcheck -S warning" "$(shellcheck -S warning -e SC1090 -f gcc "${lint_files[@]}")"
else
	report "shellcheck is not installed" "Install it (apt install shellcheck / brew install shellcheck)."
fi

report "Set PATH with ensure_dir_on_path, not PATH= or export PATH=" \
	"$(grep -HnE '^\s*(export\s+)?PATH=' "${shell_files[@]}" | allowed)"

# Comments may show example paths. grok-46-mode.ts is excluded because its example file:// links sit inside a
# prompt template literal, where a conventions-ok marker would change the prompt text the model sees.
report "Use \$HOME or ~ instead of absolute home paths in configs and scripts" \
	"$(grep -rHnE --exclude-dir=node_modules --exclude=grok-46-mode.ts '(/Users|/home)/[A-Za-z]' configs "${shell_files[@]}" 2>/dev/null |
		grep -vE '^[^:]+:[0-9]+:\s*(#|//)' | allowed)"

# Temp-file cleanup is fine; recursive deletes and writes under $HOME must honor --dry-run.
report "Wrap recursive deletes and \$HOME writes in execute/execute_quoted" \
	"$(grep -HnE '^\s*(sudo\s+)?(rm\s+-[a-zA-Z]*r|(rm|mv|cp|ln|mkdir|chmod|chown|touch)\s.*\$\{?HOME)' "${shell_files[@]}" | allowed)"

# Entry points (outside lib/) that source lib/common.sh need the bash re-exec guard first, then set -e.
for f in *.sh scripts/*.sh; do
	common=$(grep -nE '^\s*(\.|source)\s.*lib/common\.sh' "$f" | head -1 | cut -d: -f1)
	[ -n "$common" ] || continue
	guard=$(grep -nE '^\s*(\.|source)\s.*lib/require_bash\.sh' "$f" | head -1 | cut -d: -f1)
	set_e=$(grep -nE '^set -e' "$f" | head -1 | cut -d: -f1)
	if [ -z "$guard" ] || [ "$guard" -gt "$common" ] || { [ -n "$set_e" ] && [ "$set_e" -lt "$guard" ]; }; then
		report "Source lib/require_bash.sh before set -e and lib/common.sh" "$f"
	fi
done

[ "$failed" -eq 0 ] && echo "Shell checks OK"
exit "$failed"
