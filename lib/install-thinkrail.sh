#!/bin/bash
# ThinkRail installation.
# Source this file from lib/install.sh AFTER the prerequisite modules.
#
# Requires: lib/common.sh (execute_installer), lib/install-deps.sh (ensure_dir_on_path),
# lib/install.sh (run_installer)

# ThinkRail is a Pi-based IDE. It reads Pi's MCP config, so it has no separate managed profile.
# --no-modify-path keeps the upstream installer away from shell startup files.
install_thinkrail() {
	run_installer "ThinkRail" \
		'execute_installer "https://raw.githubusercontent.com/JetBrains/thinkrail/main/install.sh" "" "ThinkRail" --no-modify-path &&
		ensure_dir_on_path "$HOME/.local/bin" &&
		{ [ "$DRY_RUN" = true ] || thinkrail --version; }' \
		"command -v thinkrail" "thinkrail --version"
}
