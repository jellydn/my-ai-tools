#!/bin/bash
# OmniRoute installation.
# Source this file from lib/install.sh AFTER the prerequisite and launcher modules.
#
# Requires: lib/common.sh, lib/install.sh (for install_npm_tool),
# lib/install-deps.sh (for ensure_dir_on_path, _link_binary_on_local_bin)

# OmniRoute is a local OpenAI-compatible routing server: the clients managed by
# this repository (OpenCode, Pi, Claude Code, Codex, Grok, Factory) already
# point at http://localhost:20128/v1, but the server itself is the npm package
# `omniroute`. Its providers, combos, and keys live in ~/.omniroute (a SQLite
# database encrypted with ~/.omniroute/.env), which is live runtime data, so
# this repository never installs or commits that state. generate.sh exports a
# database backup only on explicit opt-in; see configs/omniroute/README.md.
install_omniroute() {
	if command -v omniroute >/dev/null 2>&1; then
		log_success "OmniRoute already installed"
		return 0
	fi

	if ! install_npm_tool "OmniRoute" "omniroute" "omniroute" \
		"npm install -g omniroute"; then
		return 1
	fi

	# install_npm_tool prefers Bun, whose global bin (~/.bun/bin) is often not
	# on PATH — bun only prints a fish_add_path hint for fish shells and never
	# edits the fish config. Put that directory on this session's PATH and
	# link the binary into ~/.local/bin, which shells and GUI tools already
	# search (the same pattern install_qmd_now uses).
	if [ "${DRY_RUN:-false}" != true ]; then
		local global_bin=""
		if command -v bun >/dev/null 2>&1; then
			global_bin="$(bun pm bin -g 2>/dev/null)"
		fi
		if [ -z "$global_bin" ] && command -v npm >/dev/null 2>&1; then
			global_bin="$(_npm_global_bin 2>/dev/null)"
		fi
		ensure_dir_on_path "$global_bin"
		hash -r 2>/dev/null || true
		_link_binary_on_local_bin "$(command -v omniroute 2>/dev/null)" "omniroute"
		ensure_dir_on_path "$HOME/.local/bin"
		hash -r 2>/dev/null || true

		if ! command -v omniroute >/dev/null 2>&1; then
			log_error "OmniRoute installed but 'omniroute' is not on PATH; add its global bin directory to PATH and retry."
			return 1
		fi
	fi

	log_info "First run: omniroute   (creates ~/.omniroute, dashboard on http://localhost:20128)"
	log_info "To replicate an existing setup, stop the new server and restore the exported"
	log_info "storage.sqlite + .env from configs/omniroute/ — see configs/omniroute/README.md."
	log_warning "OmniRoute listens on 0.0.0.0 with no API key by default; on untrusted networks"
	log_warning "bind loopback (OMNIROUTE_SERVER_HOST=127.0.0.1) or set REQUIRE_API_KEY=true."
}
