#!/bin/bash
# OmniRoute installation.
# Source this file from lib/install.sh AFTER the prerequisite and launcher modules.
#
# Requires: lib/common.sh, lib/install.sh (for install_npm_tool)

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

	log_info "First run: omniroute   (creates ~/.omniroute, dashboard on http://localhost:20128)"
	log_info "To replicate an existing setup, stop the new server and restore the exported"
	log_info "storage.sqlite + .env from configs/omniroute/ — see configs/omniroute/README.md."
	log_warning "OmniRoute listens on 0.0.0.0 with no API key by default; on untrusted networks"
	log_warning "bind loopback (OMNIROUTE_SERVER_HOST=127.0.0.1) or set REQUIRE_API_KEY=true."
}
