#!/usr/bin/env bats
# Tests for Pi Roam support: opt-in install, config copy into ~/.config/pi,
# and the export back to the repo.

load helpers

@test "pi-roam is off the default -y run and installs only with --with-tools=pi-roam" {
	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		for entry in "${INSTALL_SEQUENCE[@]}"; do
			eval "${entry#*:}() { echo ATTEMPT:${entry%%:*}; }"
		done
		run_install_sequence
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" != *"ATTEMPT:pi-roam"* ]]
	[[ "$output" == *"Skipping pi-roam installer (not in -y allowlist)"* ]]

	# The flag parser must accept the name, then the sequence must run it once.
	run bash "$REPO_ROOT/cli.sh" --with-tools=pi-roam --help
	[ "$status" -eq 0 ]
	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		TOOL_ALLOWLIST_YES+=(pi-roam)
		for entry in "${INSTALL_SEQUENCE[@]}"; do
			eval "${entry#*:}() { echo ATTEMPT:${entry%%:*}; }"
		done
		run_install_sequence
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[ "$(grep -c '^ATTEMPT:pi-roam$' <<<"$output")" -eq 1 ]
}

@test "install_pi_roam runs the upstream server installer unattended and fails when pi-roam is missing after it" {
	run bash -c '
		home=$(mktemp -d)
		trap '\''rm -rf "$home"'\'' EXIT
		export HOME="$home" DRY_RUN=false IS_WINDOWS=false PATH="/usr/bin:/bin"
		source "$1/cli.sh"
		execute_installer() { echo "INSTALLER:$1 ARGS:${*:4}"; }
		# run_install_sequence calls installers as a condition, where set -e
		# does not apply, so the status must come from the return value.
		if install_pi_roam; then exit 0; else exit 1; fi
	' _ "$REPO_ROOT"
	[ "$status" -ne 0 ]
	[[ "$output" == *"INSTALLER:https://pi.dev/roam/install.sh ARGS:--yes"* ]]
	[[ "$output" == *"not on PATH"* ]]
}

@test "copy_pi_roam_configs installs Pi's files into ~/.config/pi, even with XDG_CONFIG_HOME, and backs up local prompts" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$repo/configs/pi" "$repo/configs/pi-roam/prompts" "$home/.local/bin" "$home/.config/pi/prompts"
		printf "shared agents\n" >"$repo/configs/pi/AGENTS.md"
		printf "{\"mcpServers\":{}}\n" >"$repo/configs/pi/mcp.json"
		printf "repo prompt\n" >"$repo/configs/pi-roam/prompts/review.md"
		printf "mine\n" >"$home/.config/pi/prompts/local.md"
		printf "my edit\n" >"$home/.config/pi/prompts/review.md"
		printf "#!/bin/sh\n" >"$home/.local/bin/pi-roam"
		chmod +x "$home/.local/bin/pi-roam"
		# Roam reads agent files from ~/.config/pi whatever XDG_CONFIG_HOME says.
		export HOME="$home" DRY_RUN=false XDG_CONFIG_HOME="$home/xdg"
		source "$1/cli.sh"
		SCRIPT_DIR="$repo"
		copy_pi_roam_configs
		cmp "$repo/configs/pi/AGENTS.md" "$home/.config/pi/AGENTS.md"
		cmp "$repo/configs/pi/mcp.json" "$home/.config/pi/mcp.json"
		[ "$(cat "$home/.config/pi/prompts/review.md")" = "repo prompt" ]
		[ "$(cat "$home/.config/pi/prompts/review.md.bak")" = "my edit" ]
		[ -f "$home/.config/pi/prompts/local.md" ]
		[ ! -e "$home/xdg/pi" ]
		# Roam never reads ~/.pi/, so nothing may land there.
		[ ! -e "$home/.pi" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
}

@test "copy_pi_roam_configs writes nothing when Pi Roam is not installed" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		trap '\''rm -rf "$home"'\'' EXIT
		export HOME="$home" DRY_RUN=false PATH="/usr/bin:/bin"
		source "$1/cli.sh"
		copy_pi_roam_configs
		[ ! -e "$home/.config/pi" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"Pi Roam not detected"* ]]
}

@test "the shared skills reach Roam through ~/.config/pi/skills only when pi-roam is selected" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		trap '\''rm -rf "$home"'\'' EXIT
		mkdir -p "$home/.agents/skills" "$home/.config/pi"
		export HOME="$home" DRY_RUN=false IS_WINDOWS=false
		source "$1/cli.sh"
		YES_TO_ALL=true
		create_tool_skills_symlinks "$home/.agents/skills"
		[ ! -e "$home/.config/pi/skills" ]
		TOOL_ALLOWLIST_YES+=(pi-roam)
		create_tool_skills_symlinks "$home/.agents/skills"
		[ "$(readlink "$home/.config/pi/skills")" = "$home/.agents/skills" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
}

@test "generate_pi_roam_configs exports prompts without backups and reports AGENTS.md drift instead of forking it" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$repo/configs/pi" "$home/.config/pi/prompts"
		printf "new pi agents\n" >"$repo/configs/pi/AGENTS.md"
		printf "{}\n" >"$repo/configs/pi/mcp.json"
		printf "old roam agents\n" >"$home/.config/pi/AGENTS.md"
		cp "$repo/configs/pi/mcp.json" "$home/.config/pi/mcp.json"
		printf "review prompt\n" >"$home/.config/pi/prompts/review.md"
		printf "stale\n" >"$home/.config/pi/prompts/review.md.bak"
		export HOME="$home" DRY_RUN=false
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_pi_roam_configs
		[ -f "$repo/configs/pi-roam/prompts/review.md" ]
		# Installer backups must never reach the repository.
		[ ! -e "$repo/configs/pi-roam/prompts/review.md.bak" ]
		# The shared source must keep the newer Pi content.
		[ "$(cat "$repo/configs/pi/AGENTS.md")" = "new pi agents" ]
		[ ! -e "$repo/configs/pi-roam/AGENTS.md" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"AGENTS.md differs from configs/pi/AGENTS.md"* ]]
	[[ "$output" != *"mcp.json differs"* ]]
}
