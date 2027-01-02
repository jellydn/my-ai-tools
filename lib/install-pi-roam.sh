#!/bin/bash
# Pi Roam installation and config copy.
# Source this file from lib/install.sh AFTER the prerequisite module.
#
# Requires: lib/common.sh (get_pi_roam_config_dir, execute_installer),
# lib/install-deps.sh (ensure_dir_on_path), cli.sh (copy_config_file, at call time)

# Pi Roam (alpha) is Pi's self-hosted server: a browser UI, plugins, and remote
# access. Its upstream installer puts a build with its own Node in the user
# data folder and links ~/.local/bin/pi-roam. It reads agent
# files from the family folder (~/.config/pi), never from ~/.pi/ where the Pi
# CLI keeps them. See configs/pi-roam/README.md.
install_pi_roam() {
	if command -v pi-roam >/dev/null 2>&1 || [ -x "$HOME/.local/bin/pi-roam" ]; then
		log_success "Pi Roam already installed (upgrade: curl -fsSL https://pi.dev/roam/install.sh | sh -s -- --upgrade)"
		return 0
	fi

	if [ "${IS_WINDOWS:-false}" = true ]; then
		if ! command -v powershell.exe >/dev/null 2>&1; then
			log_error "PowerShell is required to install Pi Roam on Windows: https://pi.dev/roam"
			return 1
		fi
		execute "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"irm https://pi.dev/roam/install.ps1 | iex\"" || return 1
	else
		# --yes: install the server only, with no prompts and no Radius enrollment.
		execute_installer "https://pi.dev/roam/install.sh" "" "Pi Roam" --yes || return 1
		ensure_dir_on_path "$HOME/.local/bin"
		hash -r 2>/dev/null || true
		if [ "${DRY_RUN:-false}" != true ] && ! command -v pi-roam >/dev/null 2>&1; then
			log_error "Pi Roam installed but 'pi-roam' is not on PATH; add ~/.local/bin to PATH and retry."
			return 1
		fi
	fi

	log_success "Pi Roam installed"
	log_info "Start: pi-roam   (background server on http://localhost:8799; pi-roam login --link prints an owner link)"
	log_info "Remote access: pi-roam login --radius, or your own tunnel - see configs/pi-roam/README.md"
}

# Pi Roam shares Pi's agent files: AGENTS.md and mcp.json come from configs/pi/
# so the two never drift. Only Roam-only content (prompts/) lives in
# configs/pi-roam/. Skills reach Roam through the skills symlink that
# create_tool_skills_symlinks makes in the family folder.
copy_pi_roam_configs() {
	local roam_dir
	roam_dir="$(get_pi_roam_config_dir)"
	if ! command -v pi-roam >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/pi-roam" ] && [ ! -d "$roam_dir/server" ]; then
		log_info "Pi Roam not detected - skipping Pi Roam config installation"
		return 0
	fi

	log_info "Detected Pi Roam (config: $roam_dir)"
	execute_quoted mkdir -p "$roam_dir"
	copy_config_file "$SCRIPT_DIR/configs/pi/AGENTS.md" "$roam_dir/" || true
	copy_config_file "$SCRIPT_DIR/configs/pi/mcp.json" "$roam_dir/" || true

	# Additive: prompts the user adds locally survive the install.
	if [ -d "$SCRIPT_DIR/configs/pi-roam/prompts" ]; then
		execute_quoted mkdir -p "$roam_dir/prompts"
		safe_copy_dir "$SCRIPT_DIR/configs/pi-roam/prompts" "$roam_dir/prompts"
	fi

	log_success "Pi Roam configs copied"
}
