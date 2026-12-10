#!/bin/bash
# Gemini CLI (deprecated) and Antigravity CLI installers, sourced by lib/install.sh after common.sh and install-deps.sh.

install_gemini() {
	_run_gemini_install() {
		if command -v gemini &>/dev/null; then
			log_warning "Gemini CLI is already installed"
			_gemini_deprecation_warning
			return 0
		fi

		local pkg_manager
		pkg_manager=$(_verify_package_manager "Gemini CLI")

		if [ -z "$pkg_manager" ]; then
			log_error "No package manager found. Install Bun or Node.js/npm to install Gemini CLI."
			return 1
		fi

		log_info "Installing Gemini CLI with $pkg_manager..."
		if execute "$pkg_manager install -g @google/gemini-cli"; then
			log_success "Gemini CLI installed"
			_gemini_deprecation_warning
		else
			log_error "Failed to install Gemini CLI"
			return 1
		fi
	}
	run_installer "Google Gemini CLI" "_run_gemini_install" "command -v gemini" ""
}

_gemini_deprecation_warning() {
	echo ""
	log_warning "╔══════════════════════════════════════════════════════════════╗"
	log_warning "║  ⚠️  GEMINI CLI DEPRECATION NOTICE                          ║"
	log_warning "║                                                            ║"
	log_warning "║  Gemini CLI stops serving Google One / unpaid tiers on:     ║"
	log_warning "║  June 18, 2026                                             ║"
	log_warning "║                                                            ║"
	log_warning "║  API-key workflows are NOT affected.                        ║"
	log_warning "║                                                            ║"
	log_warning "║  Migrate to Antigravity CLI:                                ║"
	log_warning "║  https://antigravity.google/product/antigravity-cli         ║"
	log_warning "║  Migration guide: https://goo.gle/gemini-cli-migration      ║"
	log_warning "╚══════════════════════════════════════════════════════════════╝"
	echo ""

	if command -v agy &>/dev/null; then
		log_success "Antigravity CLI is already installed — you're all set!"
	elif [ "$YES_TO_ALL" = true ]; then
		log_info "Antigravity CLI will be installed in the next step (--yes mode)."
	elif [ -t 0 ]; then
		log_info "You'll be offered Antigravity CLI installation in the next step."
	else
		log_info "Run this script interactively or with --yes to install Antigravity CLI."
	fi
}

install_antigravity() {
	_run_antigravity_install() {
		if command -v agy &>/dev/null; then
			log_warning "Antigravity CLI is already installed"
			return 0
		fi

		if [ "$IS_WINDOWS" = true ]; then
			if command -v powershell.exe &>/dev/null; then
				execute "powershell.exe -NoProfile -ExecutionPolicy Bypass -Command \"irm https://antigravity.google/cli/install.ps1 | iex\""
			else
				log_error "PowerShell is required to install Antigravity CLI on Windows."
				log_info "Install manually: https://antigravity.google/docs/cli-getting-started"
				return 1
			fi
		else
			execute_installer "https://antigravity.google/cli/install.sh" "" "Antigravity CLI"
		fi

		log_success "Antigravity CLI installed"
	}
	run_installer "Google Antigravity CLI" "_run_antigravity_install" "command -v agy" "agy --version"
}
