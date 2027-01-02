#!/bin/bash
# Pi Roam installation. Its config copy is copy_pi_roam_configs in cli.sh.
# Source this file from lib/install.sh AFTER the prerequisite module.
#
# Requires: lib/common.sh (execute_installer), lib/install-deps.sh (ensure_dir_on_path)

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

	# install.ps1 has no unattended mode: it starts the server at the end and
	# fails the install when that start fails. Leave it to the user.
	if [ "${IS_WINDOWS:-false}" = true ]; then
		log_warning "Pi Roam is not installed automatically on Windows; its installer starts the server."
		log_info "Install it manually: powershell -c \"irm https://pi.dev/roam/install.ps1 | iex\""
		return 0
	fi

	# --yes: install the server only, with no prompts and no Radius enrollment.
	execute_installer "https://pi.dev/roam/install.sh" "" "Pi Roam" --yes || return 1
	ensure_dir_on_path "$HOME/.local/bin"
	hash -r 2>/dev/null || true
	if [ "${DRY_RUN:-false}" != true ] && ! command -v pi-roam >/dev/null 2>&1; then
		log_error "Pi Roam installed but 'pi-roam' is not on PATH; add ~/.local/bin to PATH and retry."
		return 1
	fi

	log_success "Pi Roam installed"
	log_info "Start: pi-roam   (background server on http://localhost:8799; pi-roam login --link prints an owner link)"
	log_info "Remote access: pi-roam login --radius, or your own tunnel - see configs/pi-roam/README.md"
}
