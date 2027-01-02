#!/bin/bash

# Re-exec under bash if invoked via sh/dash. lib/require_bash.sh is POSIX-compatible
# so sh can source it and trigger the re-exec before lib/common.sh is reached.
. "$(dirname "${BASH_SOURCE:-$0}")/lib/require_bash.sh"

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
source "$SCRIPT_DIR/lib/install.sh"

# Default -y categories: these tools, shared skills, and their MCP/plugins.
# Other catalog entries stay optional. Integration dependencies are separate.
# Order matches INSTALL_SEQUENCE so the two lists stay easy to compare.
TOOL_ALLOWLIST_YES=(
	qmd
	claude
	rtk
	opencode
	open-cursor
	amp
	ai-switcher
	codex
	pi
	zaly
	ctx
	grok
	open_code_review
	plannotator
)
WITH_INTEGRATIONS=true
FAILED_OPTIONAL_TOOLS=()

tool_allowed() {
	local name="$1"
	local t
	for t in "${FAILED_OPTIONAL_TOOLS[@]}"; do
		[ "$t" != "$name" ] || return 1
	done
	[ "$YES_TO_ALL" != true ] && return 0
	for t in "${TOOL_ALLOWLIST_YES[@]}"; do
		[ "$t" = "$name" ] && return 0
	done
	return 1
}

# Installers run in this order. Each entry is "<allowlist-key>:<installer>".
# Every entry is selected explicitly in yes mode; interactive runs prompt for extras.
INSTALL_SEQUENCE=(
	"qmd:handle_qmd_installation_if_needed"
	"claude:install_claude_code"
	"rtk:install_rtk"
	# OmniRoute server: the clients below already default to it (omniroute/free).
	# Opt in with --with-tools=omniroute; off the default -y allowlist.
	"omniroute:install_omniroute"
	# OpenCode 2 is the default `opencode` binary. Do not install OpenCode 1 first.
	"opencode:install_opencode2"
	"open-cursor:install_open_cursor"
	"fx:install_fx"
	"muse:install_muse"
	"amp:install_amp"
	"global-tools:install_global_tools"
	"ccs:install_ccs"
	"ai-switcher:install_ai_switcher"
	"codex:install_codex"
	"kimi_code:install_kimi_code"
	"gemini:install_gemini"
	"antigravity:install_antigravity"
	"kilo:install_kilo"
	"reasonix:install_reasonix"
	"pi:install_pi"
	# Pi Roam (alpha) server; opt in with --with-tools=pi-roam. Off the -y allowlist.
	"pi-roam:install_pi_roam"
	"omp:install_omp"
	"zaly:install_zaly"
	"commandcode:install_commandcode"
	"copilot:install_copilot"
	"cursor:install_cursor"
	"conductor:install_conductor"
	"herdr:install_herdr"
	"ctx:install_ctx"
	"hunk:install_hunk"
	"qodercli:install_qodercli"
	"deepseek_harness:install_deepseek_harness"
	"kiro:install_kiro"
	"delta:install_delta"
	"codiff:install_codiff"
	"devin:install_devin"
	"factory:install_factory"
	"cline:install_cline"
	"grok:install_grok"
	"mimo:install_mimo"
	"open_code_review:install_open_code_review"
	"plannotator:install_plannotator_if_needed"
	# OpenMausBot is a desktop app; opt in with --with-tools=openmausbot.
	"openmausbot:install_openmausbot"
)

run_install_sequence() {
	local entry key installer
	FAILED_OPTIONAL_TOOLS=()
	for entry in "${INSTALL_SEQUENCE[@]}"; do
		key="${entry%%:*}"
		installer="${entry#*:}"

		if tool_allowed "$key"; then
			if [ "$YES_TO_ALL" != true ]; then
				case "$key" in
				amp | pi | zaly | codex | opencode) ;;
				*) prompt_yn "Install optional $key" || continue ;;
				esac
			fi
			# -y installs the ctx binary only. History import stays opt-in.
			if [ "$YES_TO_ALL" = true ] && [ "$key" = "ctx" ]; then
				CTX_INSTALL_NO_SETUP=1 "$installer"
			else
				case "$key" in
				# Core agents and prerequisites for enabled integrations stay fatal.
				qmd | claude | amp | codex | ctx | plannotator) "$installer" ;;
				*)
					if ! "$installer"; then
						FAILED_OPTIONAL_TOOLS+=("$key")
						log_warning "Skipping $key after installation or verification failed; continuing with remaining tools."
					fi
					;;
				esac
			fi
		else
			log_info "Skipping $key installer (not in -y allowlist)"
		fi
		echo
	done
}

# Parse command-line arguments first (only when executed, not sourced)
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	BACKUP_DIR="$HOME/ai-tools-backup-$(date +%Y%m%d-%H%M%S)"
	DRY_RUN=false
	BACKUP=false
	PROMPT_BACKUP=true
	YES_TO_ALL=false
	VERBOSE=false

	# Track whether Amp is installed (for backlog.md dependency)
	# shellcheck disable=SC2034 # read in lib/install-deps.sh
	AMP_INSTALLED=false
	# Track whether --migrate-gemini flag was passed (standalone Gemini→Antigravity migration)
	MIGRATE_GEMINI=false
	for arg in "$@"; do
		case $arg in
		--dry-run)
			DRY_RUN=true
			shift
			;;
		--backup)
			BACKUP=true
			PROMPT_BACKUP=false
			shift
			;;
		--no-backup)
			BACKUP=false
			PROMPT_BACKUP=false
			shift
			;;
		--yes | -y)
			YES_TO_ALL=true
			shift
			;;
		--with-integrations)
			WITH_INTEGRATIONS=true
			shift
			;;
		--without-integrations)
			WITH_INTEGRATIONS=false
			shift
			;;
		--with-tools=*)
			IFS=, read -r -a requested_tools <<<"${arg#*=}"
			[ ${#requested_tools[@]} -gt 0 ] || { log_error "--with-tools requires tool names"; exit 1; }
			for requested_tool in "${requested_tools[@]}"; do
				known_tool=false
				for entry in "${INSTALL_SEQUENCE[@]}"; do
					[ "${entry%%:*}" != "$requested_tool" ] || known_tool=true
				done
				[ "$known_tool" = true ] || { log_error "Unknown optional tool: $requested_tool"; exit 1; }
				TOOL_ALLOWLIST_YES+=("$requested_tool")
			done
			shift
			;;
		-v | --verbose)
			VERBOSE=true
			shift
			;;
		--migrate-gemini)
			MIGRATE_GEMINI=true
			shift
			;;
		-h | --help)
			echo "Usage: $0 [--dry-run] [--backup] [--no-backup] [--yes|-y] [-v|--verbose] [--migrate-gemini] [--rollback]"
			echo "--yes installs Amp, Pi, Zaly, Codex, OpenCode, Claude, Grok, qmd, rtk, ctx, open-cursor, ai-switcher, open_code_review, Plannotator, shared skills, and selected agents' MCP/plugin configs."
			echo "--with-tools=name,... adds optional tools (for example fx,cursor)."
			echo "--with-integrations is the default; --without-integrations installs standalone CLIs only."
			echo "Integration dependencies are logged separately; user-memory is never selected by default."
			for entry in "${INSTALL_SEQUENCE[@]}"; do printf '%s ' "${entry%%:*}"; done
			echo
			exit 0
			;;
		--rollback)
			log_info "Rolling back last transaction..."
			rollback_transaction
			exit $?
			;;
		*)
			echo "Unknown option: $arg"
			echo "Usage: $0 [--dry-run] [--backup] [--no-backup] [--yes|-y] [-v|--verbose] [--migrate-gemini] [--rollback] [-h|--help]"
			exit 1
			;;
		esac
	done

	# Auto-detect non-interactive mode AFTER parsing arguments
	# This ensures DRY_RUN and other flags are set before any functions use them
	if is_non_interactive; then
		YES_TO_ALL=true
		log_info "Non-interactive mode detected (CI or piped input)"
	fi

fi

# Preflight check for required tools
preflight_check() {
	local missing_tools=()

	log_info "Running preflight checks..."

	local required_tools=("awk" "sed" "basename" "cat" "head" "tail" "grep" "date")
	for tool in "${required_tools[@]}"; do
		if ! command -v "$tool" &>/dev/null; then
			missing_tools+=("$tool")
		fi
	done

	if [ ${#missing_tools[@]} -gt 0 ]; then
		log_error "Missing required tools: ${missing_tools[*]}"
		log_info "Please install the missing tools and try again."
		exit 1
	fi

	log_success "All required tools available"
}

# Install MCP server with retry mechanism and better error handling
install_mcp_server() {
	local server_name="$1"
	local install_cmd="$2"
	local max_retries=3
	local retry_count=0
	local backoff=1
	local err_file
	err_file=$(make_temp_file "claude-mcp-${server_name}" "err")

	while [ $retry_count -lt $max_retries ]; do
		# Try installation
		if execute "$install_cmd" 2>"$err_file"; then
			log_success "${server_name} MCP server added (global)"
			rm -f "$err_file"
			return 0
		fi

		# Check if already installed (success case)
		if grep -qi "already" "$err_file" 2>/dev/null; then
			log_info "${server_name} already installed"
			rm -f "$err_file"
			return 0
		fi

		retry_count=$((retry_count + 1))

		# Check if retryable error and we have retries left
		if [ $retry_count -lt $max_retries ] && grep -qiE "(connection|timed?out|network|econnrefused|etimedout)" "$err_file" 2>/dev/null; then
			log_warning "${server_name} installation failed (attempt $retry_count/$max_retries) - retrying in ${backoff}s..."
			sleep "$backoff"
			backoff=$((backoff * 2))
		else
			# Not retryable or out of retries
			break
		fi
	done

	# All retries exhausted or non-retryable error
	log_error "${server_name} installation failed after ${retry_count} attempts"
	if [ -s "$err_file" ]; then
		log_error "Error details:"
		head -20 "$err_file" >&2
	fi
	log_info "You can try installing manually: $install_cmd"
	rm -f "$err_file"
	return 1
}

# Set up TMPDIR to avoid cross-device link errors
setup_tmpdir() {
	# A dry run installs nothing, so it needs no install TMPDIR and must not create one.
	[ "$DRY_RUN" = true ] && return 0
	local tmp_dir="$HOME/.claude/tmp"
	mkdir -p "$tmp_dir" 2>/dev/null || true
	export TMPDIR="$tmp_dir"
}

check_prerequisites() {
	log_info "Checking prerequisites..."

	if ! command -v git &>/dev/null; then
		log_error "Git is not installed. Please install git first."
		exit 1
	fi
	log_success "Git found"

	if [ "$IS_WINDOWS" = true ]; then
		if ! command -v node &>/dev/null || ! command -v npm &>/dev/null; then
			log_error "Native Windows package installation requires Node.js LTS with npm (Bun alone is not sufficient)."
			log_info "Run install.ps1 or install with: winget install --exact --id OpenJS.NodeJS.LTS --source winget"
			exit 1
		fi
		log_success "Node.js found ($(node --version)); using npm on native Windows"
		ensure_dir_on_path "$(_npm_global_bin)"
	elif command -v bun &>/dev/null; then
		BUN_VERSION=$(bun --version)
		log_success "Bun found ($BUN_VERSION)"
	elif command -v node &>/dev/null; then
		NODE_VERSION=$(node --version)
		log_success "Node.js found ($NODE_VERSION)"
		if [ "$YES_TO_ALL" != true ]; then handle_optional_bun_installation; fi
	else
		log_error "Neither Bun nor Node.js is installed."
		handle_bun_installation
	fi

}

# Helper: Copy a config directory if it exists in source and destination
# Usage: copy_config_dir "source_dir" "dest_parent" "dest_name"
copy_config_dir() {
	local source_dir="$1"
	local dest_parent="$2"
	local dest_name="$3"

	if [ -d "$source_dir" ]; then
		execute_quoted mkdir -p "$dest_parent"
		safe_copy_dir "$source_dir" "$dest_parent/$dest_name"
		log_success "Backed up $dest_name configs"
	fi
}

# Helper: Copy a config file if it exists in source
# If the destination already has a file with the same name, backs it up as .bak first.
# Usage: copy_config_file "source_file" "dest_dir"
copy_config_file() {
	local source_file="$1"
	local dest_dir="$2"

	if [ ! -f "$source_file" ]; then
		return 1
	fi

	execute_quoted mkdir -p "$dest_dir" || return 1

	local _filename
	_filename=$(basename "$source_file")

	# Backup existing file before overwriting
	if [ -f "$dest_dir/$_filename" ]; then
		execute_quoted cp "$dest_dir/$_filename" "$dest_dir/$_filename.bak" || true
		log_success "Backed up existing $_filename to $_filename.bak"
	fi

	execute_quoted cp -p "$source_file" "$dest_dir/" || return 1
	return 0
}

# Helper: Ensure a CLI tool is installed, prompting if interactive
# Usage: ensure_cli_tool "tool_name" "install_cmd" "version_cmd"

# Helper: Copy non-marketplace skills to universal directory only
# Usage: copy_non_marketplace_skills "source_dir"
copy_non_marketplace_skills() {
	local source_dir="$1"

	if [ ! -d "$source_dir" ] || [ -z "$(ls -A "$source_dir" 2>/dev/null)" ]; then
		return 0
	fi

	# All modern AI tools support ~/.agents/skills/ as the universal location
	# We don't copy to tool-specific directories anymore to avoid conflicts
	log_info "Skills are managed in universal directory ~/.agents/skills/"
	return 0
}

backup_configs() {
	cleanup_old_backups 5

	if [ "$PROMPT_BACKUP" = true ]; then
		if [ "$YES_TO_ALL" = true ]; then
			log_info "Auto-accepting backup (--yes flag)"
			BACKUP=true
		elif [ -t 0 ]; then
			if prompt_yn "Do you want to backup existing configurations"; then
				BACKUP=true
			fi
		else
			log_info "Skipping backup prompt in non-interactive mode (use --backup to force backup)"
		fi
	fi

	if [ "$BACKUP" = true ]; then
		log_info "Creating backup at $BACKUP_DIR..."
		execute_quoted mkdir -p "$BACKUP_DIR"

		copy_config_dir "$HOME/.claude" "$BACKUP_DIR" "claude"
		copy_config_dir "$HOME/.config/opencode" "$BACKUP_DIR" "opencode"
		copy_config_dir "$HOME/.config/amp" "$BACKUP_DIR" "amp"
		copy_config_file "$HOME/.fx/AGENTS.md" "$BACKUP_DIR/fx" || true
		copy_config_file "$HOME/.config/muse/settings.json" "$BACKUP_DIR/muse" || true
		copy_config_dir "$HOME/.codex" "$BACKUP_DIR" "codex"
		copy_config_dir "$HOME/.kimi-code" "$BACKUP_DIR" "kimi-code"
		copy_config_dir "$HOME/.gemini" "$BACKUP_DIR" "gemini"
		copy_config_dir "$HOME/.config/kilo" "$BACKUP_DIR" "kilo"
		copy_config_dir "$(get_reasonix_dir)" "$BACKUP_DIR" "reasonix"
		copy_config_dir "$HOME/.pi" "$BACKUP_DIR" "pi"
		copy_config_dir "$HOME/.omp" "$BACKUP_DIR" "omp"
		copy_config_dir "$HOME/.config/zaly" "$BACKUP_DIR" "zaly"
		copy_config_dir "$HOME/.cursor" "$BACKUP_DIR" "cursor"
		copy_config_dir "$HOME/.conductor" "$BACKUP_DIR" "conductor"
		copy_config_dir "$HOME/.factory" "$BACKUP_DIR" "factory"
		copy_config_dir "$HOME/Library/Application Support/orca/agent-hooks" "$BACKUP_DIR/orca" "agent-hooks"
		copy_config_dir "$HOME/.cline" "$BACKUP_DIR" "cline"
		copy_config_dir "$HOME/.commandcode" "$BACKUP_DIR" "commandcode"
		copy_config_dir "$HOME/.grok" "$BACKUP_DIR" "grok"
		copy_config_dir "$HOME/.config/mimocode" "$BACKUP_DIR" "mimocode"
		copy_config_dir "$HOME/.qoder" "$BACKUP_DIR" "qodercli"
		local dsh_home="${DSH_HOME:-$HOME/.dsh}"
		copy_config_file "$dsh_home/AGENTS.md" "$BACKUP_DIR/deepseek-harness" || true
		copy_config_file "$dsh_home/settings.yaml" "$BACKUP_DIR/deepseek-harness" || true
		copy_config_file "$dsh_home/cordis.patch.yml" "$BACKUP_DIR/deepseek-harness" || true
		copy_config_dir "$HOME/.kiro" "$BACKUP_DIR" "kiro"
		copy_config_file "$(get_delta_settings_dir)/settings.json" "$BACKUP_DIR/delta" || true
		copy_config_file "$HOME/.config/delta/AGENTS.md" "$BACKUP_DIR/delta" || true
		copy_config_dir "$HOME/.codiff" "$BACKUP_DIR" "codiff"
		copy_config_dir "$HOME/.config/devin" "$BACKUP_DIR" "devin"
		copy_config_dir "$HOME/.ctx" "$BACKUP_DIR" "ctx"
		copy_config_dir "${XDG_CONFIG_HOME:-$HOME/.config}/hunk" "$BACKUP_DIR" "hunk"
		copy_config_file "$HOME/.config/ai-launcher/config.json" "$BACKUP_DIR/ai-launcher" || true

		log_success "Backup completed: $BACKUP_DIR"
	fi
}

# Helper: Copy OpenCode commands, skipping my-ai-tools folder
# Usage: copy_opencode_commands "source_dir" "dest_dir"
copy_opencode_commands() {
	local source_dir="$1"
	local dest_dir="$2"

	if [ ! -d "$source_dir" ] || [ -z "$(ls -A "$source_dir" 2>/dev/null)" ]; then
		return 0
	fi

	execute_quoted mkdir -p "$dest_dir"

	for item in "$source_dir"/*; do
		if [ -d "$item" ]; then
			local command_name
			command_name="$(basename "$item")"
			[ "$command_name" = "my-ai-tools" ] && continue
			safe_copy_dir "$item" "$dest_dir/$command_name"
		elif [ -f "$item" ]; then
			execute_quoted cp "$item" "$dest_dir/"
		fi
	done
}

# Helper: Install MCP server with interactive prompts
# Usage: install_mcp_interactive "name" "install_cmd" "description"
install_mcp_interactive() {
	local name="$1"
	local install_cmd="$2"
	local description="$3"

	if [ "$YES_TO_ALL" = true ]; then
		log_info "Auto-accepting MCP server installation (--yes flag)"
		if execute "$install_cmd"; then
			log_success "$name MCP server added (global)"
		else
			log_warning "$name already installed or failed"
		fi
	elif [ -t 0 ]; then
		if prompt_yn "Install $name MCP server ($description)"; then
			if execute "$install_cmd"; then
				log_success "$name MCP server added (global)"
			else
				log_warning "$name already installed or failed"
			fi
		fi
	else
		install_mcp_server "$name" "$install_cmd"
	fi
}

copy_grok_configs() {
	local grok_status
	grok_status=$(detect_tool --detailed "grok" "$HOME/.grok") || grok_status="missing"
	if [ "$grok_status" = "missing" ]; then
		log_info "Grok CLI not detected - skipping Grok config installation"
		return 0
	fi

	log_info "Detected Grok CLI (via $grok_status)"
	execute_quoted mkdir -p "$HOME/.grok"

	copy_config_file "$SCRIPT_DIR/configs/grok/AGENTS.md" "$HOME/.grok/" || true

	copy_config_file "$SCRIPT_DIR/configs/grok/config.toml" "$HOME/.grok/" || true

	if [ -d "$SCRIPT_DIR/configs/grok/hooks" ]; then
		execute_quoted mkdir -p "$HOME/.grok/hooks"
		safe_copy_dir "$SCRIPT_DIR/configs/grok/hooks" "$HOME/.grok/hooks"
	fi

	if [ -d "$SCRIPT_DIR/configs/grok/themes" ]; then
		execute_quoted mkdir -p "$HOME/.grok/themes"
		safe_copy_dir "$SCRIPT_DIR/configs/grok/themes" "$HOME/.grok/themes"
	fi

	log_success "Grok CLI configs copied"
}

copy_mimo_configs() {
	local mimo_status
	mimo_status=$(detect_tool --detailed "mimo" "$HOME/.config/mimocode") || mimo_status="missing"
	if [ "$mimo_status" = "missing" ]; then
		log_info "MiMo-Code not detected - skipping MiMo-Code config installation"
		return 0
	fi

	log_info "Detected MiMo-Code (via $mimo_status)"
	execute_quoted mkdir -p "$HOME/.config/mimocode"

	# Single config files (AGENTS.md, mimocode.jsonc, tui.json) are copied individually.
	# mimocode.jsonc gets a backup-before-overwrite since users may customize it.
	copy_config_file "$SCRIPT_DIR/configs/mimo/AGENTS.md" "$HOME/.config/mimocode/" || true

	copy_config_file "$SCRIPT_DIR/configs/mimo/mimocode.jsonc" "$HOME/.config/mimocode/" || true

	if [ -f "$SCRIPT_DIR/configs/mimo/tui.json" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/mimo/tui.json" "$HOME/.config/mimocode/"
	fi

	# Agent and command directories get full replacement (rm -rf + safe_copy_dir)
	# These are repo-owned and should always mirror the source exactly.
	# Any user-local additions would be lost, so don't add custom agents/commands here;
	# add them directly in ~/.config/mimocode/agent/ or ~/.config/mimocode/command/ instead.
	if [ -d "$SCRIPT_DIR/configs/mimo/agent" ]; then
		execute_quoted rm -rf "$HOME/.config/mimocode/agent"
		safe_copy_dir "$SCRIPT_DIR/configs/mimo/agent" "$HOME/.config/mimocode/agent"
	fi

	if [ -d "$SCRIPT_DIR/configs/mimo/command" ]; then
		execute_quoted rm -rf "$HOME/.config/mimocode/command"
		safe_copy_dir "$SCRIPT_DIR/configs/mimo/command" "$HOME/.config/mimocode/command"
		# MiMo also reads commands/. Copy onto it without deleting other files.
		copy_opencode_commands "$SCRIPT_DIR/configs/mimo/command" "$HOME/.config/mimocode/commands"
	fi

	# Theme and plugin directories use additive copy (mkdir -p + safe_copy_dir)
	# Users may add custom themes or plugins locally that should be preserved.
	# safe_copy_dir copies repo files but does NOT remove files that already exist
	# in the destination — user additions survive the install.
	if [ -d "$SCRIPT_DIR/configs/mimo/themes" ]; then
		execute_quoted mkdir -p "$HOME/.config/mimocode/themes"
		safe_copy_dir "$SCRIPT_DIR/configs/mimo/themes" "$HOME/.config/mimocode/themes"
	fi

	if [ -d "$SCRIPT_DIR/configs/mimo/plugins" ]; then
		execute_quoted mkdir -p "$HOME/.config/mimocode/plugins"
		safe_copy_dir "$SCRIPT_DIR/configs/mimo/plugins" "$HOME/.config/mimocode/plugins"
	fi

	log_success "MiMo-Code configs copied"
}

copy_configurations() {
	log_info "Copying configurations..."

	validate_all_configs

	if tool_allowed "claude"; then
		copy_claude_configs
	else
		log_info "Skipping claude config install (not in -y allowlist)"
	fi
	if tool_allowed "opencode"; then
		copy_opencode_configs
	else
		log_info "Skipping opencode config install (not in -y allowlist)"
	fi
	if tool_allowed "fx"; then
		copy_fx_configs
	else
		log_info "Skipping fx config install (not in -y allowlist)"
	fi
	if tool_allowed "muse"; then
		copy_muse_configs
	else
		log_info "Skipping muse config install (not in -y allowlist)"
	fi
	if tool_allowed "amp"; then
		copy_amp_configs
	else
		log_info "Skipping amp config install (not in -y allowlist)"
	fi
	if tool_allowed "ai-switcher"; then
		copy_ai_launcher_configs
	else
		log_info "Skipping ai-switcher config install (not in -y allowlist)"
	fi
	if tool_allowed "codex"; then
		copy_codex_configs
	else
		log_info "Skipping codex config install (not in -y allowlist)"
	fi
	if tool_allowed "kimi_code"; then
		copy_kimi_code_configs
	else
		log_info "Skipping kimi_code config install (not in -y allowlist)"
	fi
	if tool_allowed "gemini"; then
		copy_gemini_configs
	else
		log_info "Skipping gemini config install (not in -y allowlist)"
	fi
	if tool_allowed "antigravity"; then
		copy_antigravity_configs
	else
		log_info "Skipping antigravity config install (not in -y allowlist)"
	fi
	if tool_allowed "kilo"; then
		copy_kilo_configs
	else
		log_info "Skipping kilo config install (not in -y allowlist)"
	fi
	if tool_allowed "reasonix"; then
		copy_reasonix_configs
	else
		log_info "Skipping reasonix config install (not in -y allowlist)"
	fi
	if tool_allowed "pi"; then
		copy_pi_configs
	else
		log_info "Skipping pi config install (not in -y allowlist)"
	fi
	if tool_allowed "pi-roam"; then
		copy_pi_roam_configs
	else
		log_info "Skipping pi-roam config install (not in -y allowlist)"
	fi
	if tool_allowed "omp"; then
		copy_omp_configs
	else
		log_info "Skipping omp config install (not in -y allowlist)"
	fi
	if tool_allowed "zaly"; then
		copy_zaly_configs
	else
		log_info "Skipping zaly config install (not in -y allowlist)"
	fi
	if tool_allowed "commandcode"; then
		copy_commandcode_configs
	else
		log_info "Skipping commandcode config install (not in -y allowlist)"
	fi
	if tool_allowed "copilot"; then
		copy_copilot_configs
	else
		log_info "Skipping copilot config install (not in -y allowlist)"
	fi
	if tool_allowed "cursor"; then
		copy_cursor_configs
	else
		log_info "Skipping cursor config install (not in -y allowlist)"
	fi
	if tool_allowed "conductor"; then
		copy_conductor_configs
	else
		log_info "Skipping conductor config install (not in -y allowlist)"
	fi
	if tool_allowed "herdr"; then
		copy_herdr_configs
	else
		log_info "Skipping herdr config install (not in -y allowlist)"
	fi
	if tool_allowed "ctx"; then
		copy_ctx_configs
	else
		log_info "Skipping ctx config install (not in -y allowlist)"
	fi
	if tool_allowed "hunk"; then
		copy_hunk_configs
	else
		log_info "Skipping hunk config install (not in -y allowlist)"
	fi
	if tool_allowed "qodercli"; then
		copy_qodercli_configs
	else
		log_info "Skipping qodercli config install (not in -y allowlist)"
	fi
	if tool_allowed "deepseek_harness"; then
		copy_deepseek_harness_configs
	else
		log_info "Skipping deepseek_harness config install (not in -y allowlist)"
	fi
	if tool_allowed "kiro"; then
		copy_kiro_configs
	else
		log_info "Skipping kiro config install (not in -y allowlist)"
	fi
	if tool_allowed "delta"; then
		copy_delta_configs
	else
		log_info "Skipping delta config install (not in -y allowlist)"
	fi
	if tool_allowed "codiff"; then
		copy_codiff_configs
	else
		log_info "Skipping codiff config install (not in -y allowlist)"
	fi
	if tool_allowed "devin"; then
		copy_devin_configs
	else
		log_info "Skipping devin config install (not in -y allowlist)"
	fi
	if tool_allowed "factory"; then
		copy_factory_configs
	else
		log_info "Skipping factory config install (not in -y allowlist)"
	fi
	if tool_allowed "orca"; then
		copy_orca_configs
	else
		log_info "Skipping orca config install (not in -y allowlist)"
	fi
	if tool_allowed "cline"; then
		copy_cline_configs
	else
		log_info "Skipping cline config install (not in -y allowlist)"
	fi
	if tool_allowed "grok"; then
		copy_grok_configs
	else
		log_info "Skipping grok config install (not in -y allowlist)"
	fi
	if tool_allowed "mimo"; then
		copy_mimo_configs
	else
		log_info "Skipping mimo config install (not in -y allowlist)"
	fi
	copy_best_practices
}

# Validate all config files
# Map a config file path to its tool name for -y validation gating.
# Used by validate_all_configs to skip non-allowlisted tool configs.
_validate_config_tool_name() {
	case "$1" in
	*amp/settings.json*) echo "amp" ;;
	*ai-launcher/config.json*) echo "ai-switcher" ;;
	*codex/config.json*) echo "codex" ;;
	*gemini/settings.json*) echo "gemini" ;;
	*antigravity-cli/settings.json*) echo "antigravity" ;;
	*kilo/config.json*) echo "kilo" ;;
	*reasonix/config.toml*) echo "reasonix" ;;
	*hunk/config.toml*) echo "hunk" ;;
	*muse/settings.json*) echo "muse" ;;
	*deepseek-harness/*.yaml* | *deepseek-harness/*.yml*) echo "deepseek_harness" ;;
	*delta/settings.json*) echo "delta" ;;
	*kimi-code/*.json* | *kimi-code/*.toml*) echo "kimi_code" ;;
	*pi/settings.json*) echo "pi" ;;
	*omp/*.yml* | *omp/*.yaml* | *omp/*.json*) echo "omp" ;;
	*zaly/config.json*) echo "zaly" ;;
	*commandcode/*.json*) echo "commandcode" ;;
	*cline/*.json*) echo "cline" ;;
	*factory/settings.json*) echo "factory" ;;
	*) echo "unknown" ;;
	esac
}

validate_all_configs() {
	log_info "Validating configuration files..."
	local config_validation_failed=false

	# Validate Claude Code configs
	if tool_allowed "claude"; then
		if ! validate_config_with_schema "$SCRIPT_DIR/configs/claude/settings.json"; then
			log_error "Claude Code settings.json failed validation"
			config_validation_failed=true
		fi
		if ! validate_config "$SCRIPT_DIR/configs/claude/mcp-servers.json"; then
			log_error "Claude Code mcp-servers.json failed validation"
			config_validation_failed=true
		fi
	fi

	# Validate OpenCode config
	if tool_allowed "opencode"; then
		if [ -f "$SCRIPT_DIR/configs/opencode/opencode.json" ]; then
			if ! validate_config_with_schema "$SCRIPT_DIR/configs/opencode/opencode.json"; then
				log_error "OpenCode config failed validation"
				config_validation_failed=true
			fi
		fi
	fi

	# Validate other tool configs — only for allowed tools under -y
	local _vtool
	for config_file in "$SCRIPT_DIR/configs/amp/settings.json" \
		"$SCRIPT_DIR/configs/ai-launcher/config.json" \
		"$SCRIPT_DIR/configs/codex/config.json" \
		"$SCRIPT_DIR/configs/gemini/settings.json" \
		"$SCRIPT_DIR/configs/antigravity-cli/settings.json" \
		"$SCRIPT_DIR/configs/kilo/config.json" \
		"$SCRIPT_DIR/configs/reasonix/config.toml" \
		"$SCRIPT_DIR/configs/hunk/config.toml" \
		"$SCRIPT_DIR/configs/muse/settings.json" \
		"$SCRIPT_DIR/configs/deepseek-harness/settings.yaml" \
		"$SCRIPT_DIR/configs/deepseek-harness/cordis.patch.yml" \
		"$SCRIPT_DIR/configs/delta/settings.json" \
		"$SCRIPT_DIR/configs/kimi-code/config.toml" \
		"$SCRIPT_DIR/configs/kimi-code/mcp.json" \
		"$SCRIPT_DIR/configs/pi/settings.json" \
		"$SCRIPT_DIR/configs/omp/config.yml" \
		"$SCRIPT_DIR/configs/zaly/config.json" \
		"$SCRIPT_DIR/configs/commandcode/settings.json" \
		"$SCRIPT_DIR/configs/commandcode/mcp.json" \
		"$SCRIPT_DIR/configs/cline/mcp-settings.json" \
		"$SCRIPT_DIR/configs/cline/models.json" \
		"$SCRIPT_DIR/configs/factory/settings.json"; do
		_vtool=$(_validate_config_tool_name "$config_file")
		if ! tool_allowed "$_vtool"; then
			[ "$YES_TO_ALL" = true ] && log_info "Skipping config validation for $_vtool (not in -y allowlist)"
			continue
		fi
		if [ -f "$config_file" ] && ! validate_config "$config_file"; then
			log_error "Config validation failed: $config_file"
			config_validation_failed=true
		fi
	done

	if tool_allowed "antigravity"; then
		for config_file in "$SCRIPT_DIR"/configs/antigravity-cli/plugins/*/plugin.json \
			"$SCRIPT_DIR"/configs/antigravity-cli/plugins/*/mcp_config.json; do
			if [ -f "$config_file" ] && ! validate_config "$config_file"; then
				log_error "Config validation failed: $config_file"
				config_validation_failed=true
			fi
		done
	fi

	if [ "$config_validation_failed" = true ]; then
		log_warning "Some configuration files failed validation"
		if [ "$YES_TO_ALL" = false ] && [ -t 0 ]; then
			if ! prompt_yn "Continue anyway"; then
				log_error "Installation aborted due to config validation failures"
				exit 1
			fi
		else
			log_info "Continuing despite validation failures (--yes or non-interactive mode)"
		fi
	else
		log_success "All configuration files validated successfully"
	fi
}

copy_claude_configs() {
	execute_quoted mkdir -p "$HOME/.claude"

	# Copy core configs
	execute_quoted cp "$SCRIPT_DIR/configs/claude/settings.json" "$HOME/.claude/settings.json"
	execute_quoted cp "$SCRIPT_DIR/configs/claude/mcp-servers.json" "$HOME/.claude/mcp-servers.json"
	execute_quoted cp "$SCRIPT_DIR/configs/claude/CLAUDE.md" "$HOME/.claude/CLAUDE.md"

	# Copy directories
	execute_quoted rm -rf "$HOME/.claude/commands"
	safe_copy_dir "$SCRIPT_DIR/configs/claude/commands" "$HOME/.claude/commands"

	if [ -d "$SCRIPT_DIR/configs/claude/agents" ]; then
		safe_copy_dir "$SCRIPT_DIR/configs/claude/agents" "$HOME/.claude/agents"
	fi

	if [ -d "$SCRIPT_DIR/configs/claude/hooks" ]; then
		execute_quoted mkdir -p "$HOME/.claude/hooks"
		safe_copy_dir "$SCRIPT_DIR/configs/claude/hooks" "$HOME/.claude/hooks"
		log_success "Claude Code hooks installed"
	fi

	# Add MCP servers
	setup_claude_mcp_servers

	log_success "Claude Code configs copied"
}

# Install MCP servers from central registry with interactive prompts
# Usage: install_mcp_servers_from_registry <tool_cmd> [registry_file]
install_mcp_servers_from_registry() {
	local tool_cmd="${1:-claude}"
	local registry_file="${2:-$SCRIPT_DIR/configs/mcp-registry.json}"
	local installed_count=0
	local skipped_count=0
	local failed_count=0

	if ! command -v jq &>/dev/null; then
		log_warning "jq not found. Cannot parse MCP registry. Install jq to use registry-based MCP installation."
		return 1
	fi

	if [ ! -f "$registry_file" ]; then
		log_warning "MCP registry not found: $registry_file"
		return 1
	fi

	local script_runner
	script_runner=$(_detect_script_runner)

	if [ -z "$script_runner" ]; then
		log_warning "No script runner found (bunx or npx). Cannot install registry MCP servers."
		return 1
	fi

	log_info "Loading MCP servers from registry (using $script_runner)..."

	local summary_lines=()

	# Extract all server data as NDJSON (one object per line) for lossless field parsing
	# Keys: key, name, description, command, args, requires, category
	# Read from FD 3 so stdin stays attached to the terminal for prompt_yn.
	# One compact JSON object per line — lossless for newlines in fields,
	# empty vs [""] args, and embedded delimiter characters.
	while IFS= read -r record <&3; do
		[ -n "$record" ] || continue

		local server_name name description command category
		server_name=$(jq -r '.key' <<<"$record")
		name=$(jq -r '.name' <<<"$record")
		description=$(jq -r '.description' <<<"$record")
		command=$(jq -r '.command' <<<"$record")
		category=$(jq -r '.category' <<<"$record")

		# Substitute {{SCRIPT_RUNNER}} placeholder (POSIX: use sed, not ${}//)
		command=$(printf '%s\n' "$command" | sed "s|{{SCRIPT_RUNNER}}|$script_runner|g")

		# Parse args by JSON index so empty arrays and empty-string args stay distinct
		local args_array=()
		local args_len i
		args_len=$(jq '.args | length' <<<"$record")
		for ((i = 0; i < args_len; i++)); do
			args_array+=("$(jq -r --argjson i "$i" '.args[$i]' <<<"$record")")
		done

		# Check prerequisites
		local prereqs_met=true
		local missing_prereqs=()
		local requires_len prereq
		requires_len=$(jq '.requires | length' <<<"$record")
		for ((i = 0; i < requires_len; i++)); do
			prereq=$(jq -r --argjson i "$i" '.requires[$i]' <<<"$record")
			[ -z "$prereq" ] && continue

			if ! command -v "$prereq" &>/dev/null; then
				case "$prereq" in
				"fff-mcp")
					log_info "Auto-installing prerequisite: $prereq"
					install_fff_mcp_now && continue
					;;
				"logpilot")
					log_info "Auto-installing prerequisite: $prereq"
					install_logpilot_now && continue
					;;
				"sem-mcp")
					log_info "Auto-installing prerequisite: $prereq"
					install_sem_now && continue
					;;
				"codebase-memory-mcp")
					log_info "Auto-installing prerequisite: $prereq"
					install_codebase_memory_mcp_now && continue
					;;
				esac
				prereqs_met=false
				missing_prereqs+=("$prereq")
			fi
		done

		if [ "$prereqs_met" = false ]; then
			log_info "Skipping $name - requires: ${missing_prereqs[*]}"
			summary_lines+=("⏭️  $name (skipped - requires: ${missing_prereqs[*]})")
			skipped_count=$((skipped_count + 1))
			continue
		fi

		# Build install command
		local install_cmd="$tool_cmd mcp add --scope user --transport stdio $server_name --"
		install_cmd="$install_cmd $(printf '%q' "$command")"
		for arg in "${args_array[@]}"; do
			install_cmd="$install_cmd $(printf '%q' "$arg")"
		done

		local prompt_msg="Install $name MCP server"
		[ -n "$description" ] && prompt_msg="$prompt_msg ($description)"
		[ -n "$category" ] && prompt_msg="$prompt_msg [category: $category]"

		# Determine install mode
		local mode="skip"
		if [ "$YES_TO_ALL" = true ]; then
			mode="auto"
		elif [ -t 0 ]; then
			if prompt_yn "$prompt_msg"; then
				mode="install"
			else
				log_info "Skipped $name (user declined)"
				summary_lines+=("❌ $name (declined)")
				skipped_count=$((skipped_count + 1))
				continue
			fi
		fi

		if [ "$mode" = "skip" ]; then
			log_info "Skipping $name (non-interactive mode, use --yes to auto-install)"
			summary_lines+=("⏭️  $name (skipped - non-interactive)")
			skipped_count=$((skipped_count + 1))
			continue
		fi

		# Execute installation
		[ "$mode" = "auto" ] && log_info "Auto-installing $name (--yes flag)" || log_info "Installing $name..."

		local err_file
		err_file=$(make_temp_file "${tool_cmd}-mcp-${server_name}" "err")

		if execute "$install_cmd" 2>"$err_file"; then
			log_success "$name installed"
			summary_lines+=("✅ $name")
			installed_count=$((installed_count + 1))
		elif grep -qi "already" "$err_file" 2>/dev/null; then
			log_info "$name already installed"
			summary_lines+=("✅ $name (already installed)")
		else
			log_warning "$name installation failed"
			summary_lines+=("⚠️  $name (failed)")
			failed_count=$((failed_count + 1))
		fi
		rm -f "$err_file"
	done 3< <(jq -c '
		.mcpServers | to_entries[] | {
			key: .key,
			name: (.value.name // ""),
			description: (.value.description // ""),
			command: (.value.command // ""),
			args: (.value.args // []),
			requires: (.value.requires // []),
			category: (.value.category // "")
		}
	' "$registry_file")

	log_info ""
	log_info "MCP Server Installation Summary:"
	log_info "────────────────────────────────"
	for line in "${summary_lines[@]}"; do
		log_info "  $line"
	done
	log_info "────────────────────────────────"
	log_info "Installed: $installed_count | Skipped: $skipped_count | Failed: $failed_count"

	return 0
}

setup_claude_mcp_servers() {
	if ! command -v claude &>/dev/null; then
		return 0
	fi

	log_info "Setting up Claude Code MCP servers (global scope)..."

	# Try registry-based installation first
	if install_mcp_servers_from_registry "claude"; then
		log_success "MCP server setup complete via registry"
	else
		# Fallback to legacy method if registry fails
		log_info "Falling back to legacy MCP installation method..."
		local script_runner
		script_runner=$(_detect_script_runner)
		if [ -z "$script_runner" ]; then
			log_warning "No script runner found (bunx or npx). Skipping legacy MCP installation."
		else
			install_mcp_interactive "context7" "claude mcp add --scope user --transport stdio context7 -- $script_runner -y @upstash/context7-mcp@latest" "documentation lookup"
			install_mcp_interactive "sequential-thinking" "claude mcp add --scope user --transport stdio sequential-thinking -- $script_runner -y @modelcontextprotocol/server-sequential-thinking" "multi-step reasoning"
		fi

		handle_qmd_installation_if_needed
		if command -v qmd &>/dev/null; then
			install_mcp_interactive "qmd" "claude mcp add --scope user --transport stdio qmd -- qmd mcp" "knowledge management"
		else
			log_warning "qmd not found. MCP setup skipped. Install with: bun install -g @tobilu/qmd"
		fi

		handle_fff_mcp_installation_if_needed
		if command -v fff-mcp &>/dev/null; then
			install_mcp_interactive "fff" "claude mcp add --scope user --transport stdio fff -- fff-mcp" "fast file search with memory"
		else
			log_warning "fff-mcp not found. MCP setup skipped. Install with: curl -fsSL https://dmtrkovalenko.dev/install-fff-mcp.sh | bash"
		fi

		handle_sem_installation_if_needed
		if command -v sem-mcp &>/dev/null; then
			install_mcp_interactive "sem" "claude mcp add --scope user --transport stdio sem -- sem-mcp" "semantic version control"
		else
			log_warning "sem-mcp not found. MCP setup skipped. Install with: cargo install --git https://github.com/Ataraxy-Labs/sem sem-mcp"
		fi

		handle_logpilot_installation_if_needed
		if command -v logpilot &>/dev/null; then
			install_mcp_interactive "logpilot" "claude mcp add --scope user --transport stdio logpilot -- logpilot mcp-server" "log analysis"
		else
			log_warning "logpilot not found. MCP setup skipped. Install with: cargo install logpilot"
		fi

		log_success "MCP server setup complete (legacy mode)"
	fi
}

setup_commandcode_mcp_servers() {
	if [ ! -d "$HOME/.commandcode" ]; then
		return 0
	fi

	log_info "Setting up Command Code MCP servers..."

	local mcp_file="$SCRIPT_DIR/configs/commandcode/mcp.json"
	if [ ! -f "$mcp_file" ]; then
		log_warning "Command Code MCP config not found: $mcp_file"
		return 1
	fi

	if ! validate_config "$mcp_file"; then
		log_error "Command Code mcp.json failed validation"
		return 1
	fi

	if ! jq -e '.mcpServers | type == "object"' "$mcp_file" >/dev/null 2>&1; then
		log_error "Command Code mcp.json must contain an object field: mcpServers"
		return 1
	fi

	# Ensure optional prerequisites are available
	handle_qmd_installation_if_needed
	handle_fff_mcp_installation_if_needed
	handle_logpilot_installation_if_needed
	handle_sem_installation_if_needed

	local dest_file="$HOME/.commandcode/mcp.json"

	# Merge with existing user config, warn if jq is missing, otherwise copy directly
	if [ -f "$dest_file" ]; then
		if command -v jq &>/dev/null; then
			log_info "Merging with existing Command Code MCP config..."
			local merged_file
			merged_file=$(make_temp_file "commandcode-mcp" "json")
			if jq -s '
				(.[0] // {}) as $existing |
				(.[1] // {}) as $repo |
				($existing * $repo)
				| .mcpServers = (($existing.mcpServers // {}) + ($repo.mcpServers // {}))
			' "$dest_file" "$mcp_file" >"$merged_file"; then
				execute_quoted cp -p "$merged_file" "$dest_file" || return 1
				rm -f "$merged_file"
				log_success "Command Code MCP servers configured (merged)"
			else
				rm -f "$merged_file"
				log_error "Failed to merge Command Code MCP config"
				return 1
			fi
		else
			log_warning "Existing mcp.json found but jq is not installed. Install jq to merge configs, or manually update $dest_file"
			return 1
		fi
	else
		if copy_config_file "$mcp_file" "$HOME/.commandcode/"; then
			log_success "Command Code MCP servers configured"
		else
			log_error "Failed to copy Command Code MCP config"
			return 1
		fi
	fi
}

copy_opencode_configs() {
	local opencode_status="missing"
	# `opencode` is OpenCode 2. `opencode2` is only a leftover beta binary.
	if _opencode_v2_installed; then
		opencode_status="command-v2"
	elif command -v opencode &>/dev/null; then
		opencode_status="command-v1"
	elif [ -d "$HOME/.config/opencode" ]; then
		opencode_status="directory"
	fi

	if [ "$opencode_status" = "missing" ]; then
		log_info "OpenCode 1/2 not detected - skipping OpenCode config installation"
		return 0
	fi

	log_info "Detected OpenCode (via $opencode_status)"
	execute_quoted mkdir -p "$HOME/.config/opencode"
	execute_quoted cp "$SCRIPT_DIR/configs/opencode/opencode.json" "$HOME/.config/opencode/"
	copy_config_file "$SCRIPT_DIR/configs/opencode/AGENTS.md" "$HOME/.config/opencode/" || true

	execute_quoted rm -rf "$HOME/.config/opencode/agent"
	safe_copy_dir "$SCRIPT_DIR/configs/opencode/agent" "$HOME/.config/opencode/agent"

	execute_quoted rm -rf "$HOME/.config/opencode/command"
	copy_opencode_commands "$SCRIPT_DIR/configs/opencode/command" "$HOME/.config/opencode/command"
	# OpenCode 2 also reads commands/. Older Plannotator stubs there shadow the plugin.
	copy_opencode_commands "$SCRIPT_DIR/configs/opencode/command" "$HOME/.config/opencode/commands"

	log_success "OpenCode configs copied"
}

copy_fx_configs() {
	local fx_status
	fx_status=$(detect_tool --detailed "fx" "$HOME/.fx") || fx_status="missing"
	if [ "$fx_status" = "missing" ]; then
		log_info "fx not detected - skipping fx config installation"
		return 0
	fi

	log_info "Detected fx (via $fx_status)"
	execute_quoted mkdir -p "$HOME/.fx"
	copy_config_file "$SCRIPT_DIR/configs/fx/AGENTS.md" "$HOME/.fx/" || return 1
	log_success "fx configs copied"
}

copy_muse_configs() {
	local muse_status
	muse_status=$(detect_tool --detailed "muse" "$HOME/.config/muse") || muse_status="missing"
	if [ "$muse_status" = "missing" ]; then
		log_info "Muse Code not detected - skipping Muse Code config installation"
		return 0
	fi

	log_info "Detected Muse Code (via $muse_status)"
	execute_quoted mkdir -p "$HOME/.config/muse"
	local muse_src="$SCRIPT_DIR/configs/muse/settings.json"
	local muse_dest="$HOME/.config/muse/settings.json"
	if [ -f "$muse_dest" ]; then
		if ! command -v jq &>/dev/null; then
			log_warning "Existing Muse settings found but jq is not installed. Install jq to merge configs, or manually update $muse_dest"
			return 1
		fi
		local muse_merged
		muse_merged=$(make_temp_file "muse-settings" "json")
		if jq -s '
			.[0] as $existing |
			.[1] as $src |
			$existing + ($src | with_entries(select(.key == "schema_version" or .key == "mcpServers" or .key == "mcp_servers")))
			| with_entries(select(.value != null))
		' "$muse_dest" "$muse_src" >"$muse_merged"; then
			execute_quoted cp -p "$muse_merged" "$muse_dest" || {
				rm -f "$muse_merged"
				return 1
			}
			rm -f "$muse_merged"
			log_success "Muse Code configs merged"
			return 0
		else
			rm -f "$muse_merged"
			log_error "Failed to merge Muse Code settings"
			return 1
		fi
	fi
	copy_config_file "$muse_src" "$HOME/.config/muse/" || return 1
	log_success "Muse Code configs copied"
}

copy_amp_configs() {
	local amp_status
	amp_status=$(detect_tool --detailed "amp" "$HOME/.config/amp") || amp_status="missing"
	if [ "$amp_status" = "missing" ]; then
		log_info "Amp not detected - skipping Amp config installation"
		return 0
	fi

	log_info "Detected Amp (via $amp_status)"
	execute_quoted mkdir -p "$HOME/.config/amp"
	execute_quoted cp "$SCRIPT_DIR/configs/amp/settings.json" "$HOME/.config/amp/"
	if [ -f "$SCRIPT_DIR/configs/amp/orb-dispatch.sh" ]; then
		# Install a real file, not a link: install.sh removes its temporary
		# checkout after install, so a link would go dangling. Stage the copy
		# with mktemp, which creates the stage file exclusively: a leftover
		# link at a fixed name could redirect the copy or the rename. Keep
		# the stage next to the destination so the rename below is atomic,
		# and on any failure warn and keep the installed dispatcher instead
		# of aborting the install under set -e. The rename replaces a
		# destination link instead of writing through it.
		local amp_dispatch="$HOME/.config/amp/orb-dispatch.sh"
		local amp_dispatch_template="$HOME/.config/amp/.orb-dispatch.sh.XXXXXX"
		local amp_dispatch_stage=""
		if [ "$DRY_RUN" = true ]; then
			# execute_quoted only logs under --dry-run, so mktemp never runs
			# and the captured stage path would be empty. Use the template so
			# the plan still names the staged file and the destination.
			amp_dispatch_stage="$amp_dispatch_template"
			execute_quoted mktemp "$amp_dispatch_template"
		elif ! amp_dispatch_stage="$(execute_quoted mktemp "$amp_dispatch_template")"; then
			log_warning "Failed to stage the orb dispatcher - keeping the installed one"
		fi

		if [ -n "$amp_dispatch_stage" ]; then
			# chmod u+x sets the owner execute bit explicitly: chmod +x adds
			# no execute bit at all under a restrictive umask such as 0177.
			if execute_quoted cp "$SCRIPT_DIR/configs/amp/orb-dispatch.sh" "$amp_dispatch_stage" &&
				execute_quoted chmod u+x "$amp_dispatch_stage"; then
				# A link to a directory would make the rename move the staged file
				# into it instead of replacing the path.
				if [ -L "$amp_dispatch" ] && [ -d "$amp_dispatch" ]; then
					execute_quoted rm -f "$amp_dispatch"
				fi
				# A real directory cannot be replaced by the rename: mv would move
				# the staged file into it and leave the dispatcher path a
				# directory, which Amp cannot execute.
				if [ -d "$amp_dispatch" ]; then
					log_warning "The orb dispatcher path is a directory - keeping the installed one"
					execute_quoted rm -f "$amp_dispatch_stage"
				elif ! execute_quoted mv -f "$amp_dispatch_stage" "$amp_dispatch"; then
					log_warning "Failed to install the orb dispatcher - keeping the installed one"
					execute_quoted rm -f "$amp_dispatch_stage"
				fi
			else
				log_warning "Failed to install the orb dispatcher - keeping the installed one"
				execute_quoted rm -f "$amp_dispatch_stage"
			fi
		fi
	fi

	if [ -f "$SCRIPT_DIR/configs/amp/AGENTS.md" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/amp/AGENTS.md" "$HOME/.config/amp/"
		copy_config_file "$SCRIPT_DIR/configs/amp/AGENTS.md" "$HOME/.config/"
	fi

	# Copy plugins
	if [ -d "$SCRIPT_DIR/configs/amp/plugins" ]; then
		execute_quoted mkdir -p "$HOME/.config/amp/plugins"
		local plugin_dir
		for plugin_dir in "$SCRIPT_DIR/configs/amp/plugins"/*; do
			if [ -d "$plugin_dir" ]; then
				local plugin_name
				plugin_name="$(basename "$plugin_dir")"
				safe_copy_dir "$plugin_dir" "$HOME/.config/amp/plugins/$plugin_name"
			elif [ -f "$plugin_dir" ]; then
				copy_config_file "$plugin_dir" "$HOME/.config/amp/plugins"
			fi
		done
	fi

	# Copy shared library modules (not plugins — Amp does not scan lib/)
	if [ -d "$SCRIPT_DIR/configs/amp/lib" ]; then
		execute_quoted mkdir -p "$HOME/.config/amp/lib"
		safe_copy_dir "$SCRIPT_DIR/configs/amp/lib" "$HOME/.config/amp/lib"
	fi

	# Migration: remove stale helper modules previously installed as plugins.
	# fusion-watchdog.ts was relocated from plugins/ to lib/ — a stale copy in
	# the plugins directory causes "Plugin must export a default function" crashes.
	local stale_plugin="$HOME/.config/amp/plugins/fusion-watchdog.ts"
	if [ -f "$stale_plugin" ]; then
		execute "rm -f \"$stale_plugin\""
		if [ "$DRY_RUN" != true ]; then
			log_info "Removed stale plugin: fusion-watchdog.ts (relocated to lib/)"
		fi
	fi

	log_success "Amp configs copied"
}

copy_ai_launcher_configs() {
	local ai_launcher_status
	ai_launcher_status=$(detect_tool --detailed "ai-launcher" "$HOME/.config/ai-launcher" "$HOME/.config/ai-launcher/config.json") || ai_launcher_status="missing"
	if [ "$ai_launcher_status" = "missing" ]; then
		log_info "ai-launcher not detected - skipping ai-launcher config installation"
		return 0
	fi

	log_info "Detected ai-launcher (via $ai_launcher_status)"
	execute_quoted mkdir -p "$HOME/.config/ai-launcher"
	if copy_config_file "$SCRIPT_DIR/configs/ai-launcher/config.json" "$HOME/.config/ai-launcher"; then
		log_success "ai-launcher configs copied"
	else
		log_info "ai-launcher config not found in source, preserving existing"
	fi
}

copy_codex_configs() {
	local codex_status
	codex_status=$(detect_tool --detailed "codex" "$HOME/.codex") || codex_status="missing"
	if [ "$codex_status" = "missing" ]; then
		log_info "Codex CLI not detected - skipping Codex config installation"
		return 0
	fi

	log_info "Detected Codex CLI (via $codex_status)"
	execute_quoted mkdir -p "$HOME/.codex"

	copy_config_file "$SCRIPT_DIR/configs/codex/AGENTS.md" "$HOME/.codex/" || true
	copy_config_file "$SCRIPT_DIR/configs/codex/config.json" "$HOME/.codex/" || true

	copy_config_file "$SCRIPT_DIR/configs/codex/config.toml" "$HOME/.codex/" || true
	copy_config_file "$SCRIPT_DIR/configs/codex/1m.config.toml" "$HOME/.codex/" || true
	copy_config_file "$SCRIPT_DIR/configs/codex/hooks.json" "$HOME/.codex/" || true

	if [ -d "$SCRIPT_DIR/configs/codex/themes" ]; then
		execute_quoted mkdir -p "$HOME/.codex/themes"
		safe_copy_dir "$SCRIPT_DIR/configs/codex/themes" "$HOME/.codex/themes"
	fi

	if [ -d "$SCRIPT_DIR/configs/codex/agents" ]; then
		execute_quoted rm -rf "$HOME/.codex/agents"
		safe_copy_dir "$SCRIPT_DIR/configs/codex/agents" "$HOME/.codex/agents"
		log_success "Codex CLI agents copied"
	fi

	log_success "Codex CLI configs copied"
}

copy_kimi_code_configs() {
	local kimi_status
	kimi_status=$(detect_tool --detailed "kimi" "$HOME/.kimi-code") || kimi_status="missing"
	if [ "$kimi_status" = "missing" ]; then
		log_info "Kimi Code CLI not detected - skipping Kimi Code config installation"
		return 0
	fi

	log_info "Detected Kimi Code CLI (via $kimi_status)"
	execute_quoted mkdir -p "$HOME/.kimi-code"

	copy_config_file "$SCRIPT_DIR/configs/kimi-code/AGENTS.md" "$HOME/.kimi-code/" || true
	copy_config_file "$SCRIPT_DIR/configs/kimi-code/config.toml" "$HOME/.kimi-code/" || true
	copy_config_file "$SCRIPT_DIR/configs/kimi-code/mcp.json" "$HOME/.kimi-code/" || true

	if [ -d "$SCRIPT_DIR/configs/kimi-code/skills" ]; then
		execute_quoted mkdir -p "$HOME/.kimi-code/skills"
		safe_copy_dir "$SCRIPT_DIR/configs/kimi-code/skills" "$HOME/.kimi-code/skills"
	fi

	log_success "Kimi Code CLI configs copied"
}

copy_gemini_configs() {
	local gemini_status
	gemini_status=$(detect_tool --detailed "gemini" "$HOME/.gemini") || gemini_status="missing"
	if [ "$gemini_status" = "missing" ]; then
		log_info "Gemini CLI not detected - skipping Gemini config installation"
		return 0
	fi

	log_info "Detected Gemini CLI (via $gemini_status)"
	log_warning "⚠️  Gemini CLI deprecation: Google One / unpaid tiers stop working June 18, 2026"
	log_warning "    Migrate to Antigravity CLI: https://antigravity.google/product/antigravity-cli"
	log_warning "    Migration guide: https://goo.gle/gemini-cli-migration"
	log_info "Copying Gemini configs (retained for API-key users and migration compatibility)..."
	execute_quoted mkdir -p "$HOME/.gemini"

	copy_config_file "$SCRIPT_DIR/configs/gemini/AGENTS.md" "$HOME/.gemini/" || true
	copy_config_file "$SCRIPT_DIR/configs/gemini/GEMINI.md" "$HOME/.gemini/" || true
	copy_config_file "$SCRIPT_DIR/configs/gemini/settings.json" "$HOME/.gemini/" || true

	execute_quoted rm -rf "$HOME/.gemini/agents"
	safe_copy_dir "$SCRIPT_DIR/configs/gemini/agents" "$HOME/.gemini/agents"

	execute_quoted rm -rf "$HOME/.gemini/commands"
	safe_copy_dir "$SCRIPT_DIR/configs/gemini/commands" "$HOME/.gemini/commands"

	execute_quoted rm -rf "$HOME/.gemini/policies"
	execute_quoted mkdir -p "$HOME/.gemini/policies"
	safe_copy_dir "$SCRIPT_DIR/configs/gemini/policies" "$HOME/.gemini/policies"

	log_success "Gemini CLI configs copied"
}

copy_antigravity_configs() {
	local antigravity_home="$HOME/.gemini/antigravity-cli"
	local antigravity_status="missing"

	if command -v agy &>/dev/null; then
		antigravity_status="command"
	elif [ -d "$antigravity_home" ]; then
		antigravity_status="config-dir"
	elif [ -d "$HOME/.gemini" ] || command -v gemini &>/dev/null; then
		antigravity_status="gemini-migration"
	fi

	if [ "$antigravity_status" = "missing" ]; then
		log_info "Antigravity CLI not detected - skipping Antigravity config installation"
		return 0
	fi

	log_info "Detected Antigravity CLI setup path (via $antigravity_status)"
	execute_quoted mkdir -p "$antigravity_home"

	copy_config_file "$SCRIPT_DIR/configs/antigravity-cli/settings.json" "$antigravity_home/" || true
	copy_config_file "$SCRIPT_DIR/configs/antigravity-cli/keybindings.json" "$antigravity_home/" || true
	copy_config_file "$SCRIPT_DIR/configs/antigravity-cli/statusline.sh" "$antigravity_home/" || true
	execute_quoted chmod +x "$antigravity_home/statusline.sh"
	configure_antigravity_statusline "$antigravity_home"

	if [ -d "$SCRIPT_DIR/configs/antigravity-cli/plugins" ]; then
		execute_quoted mkdir -p "$antigravity_home/plugins"
		for plugin_dir in "$SCRIPT_DIR/configs/antigravity-cli/plugins"/*; do
			[ -d "$plugin_dir" ] || continue
			local plugin_name
			plugin_name="$(basename "$plugin_dir")"
			safe_copy_dir "$plugin_dir" "$antigravity_home/plugins/$plugin_name"
		done
	fi

	migrate_gemini_plugins_to_antigravity "$antigravity_home"
	normalize_antigravity_mcp_configs "$antigravity_home"

	log_success "Antigravity CLI configs copied"
}

configure_antigravity_statusline() {
	local antigravity_home="$1"
	local settings_file="$antigravity_home/settings.json"

	if ! command -v jq &>/dev/null; then
		log_warning "jq not found - skipping Antigravity status line setup"
		return 0
	fi

	if [ ! -f "$settings_file" ]; then
		execute_quoted mkdir -p "$antigravity_home"
		if [ "$DRY_RUN" = true ]; then
			log_info "[DRY RUN] Would create $settings_file"
		else
			printf '{}\n' >"$settings_file"
		fi
	fi

	local updated_file
	updated_file=$(make_temp_file "antigravity-settings" "json")
	if jq '.statusLine = {"type": "command", "command": "bash ~/.gemini/antigravity-cli/statusline.sh", "enabled": true}' "$settings_file" >"$updated_file"; then
		execute_quoted cp -p "$updated_file" "$settings_file"
		log_success "Antigravity status line configured"
	else
		log_warning "Failed to configure Antigravity status line"
	fi
	rm -f "$updated_file"
}

# Standalone Gemini CLI → Antigravity CLI migration
# Triggered by --migrate-gemini flag. Installs Antigravity, ensures jq,
# imports Gemini extensions, and copies Antigravity configs — all in one step.
migrate_gemini_to_antigravity() {
	echo "╔══════════════════════════════════════════════════════════════╗"
	echo "║        Gemini CLI → Antigravity CLI Migration                ║"
	echo "╚══════════════════════════════════════════════════════════════╝"
	echo

	log_info "Gemini CLI deprecation: Google One / unpaid tiers stop working June 18, 2026"
	log_info "Migration guide: https://goo.gle/gemini-cli-migration"
	echo

	# Step 1: Install Antigravity CLI (delegates to existing installer)
	log_info "Step 1/3: Installing Antigravity CLI..."
	install_antigravity
	echo

	# Step 2: Ensure jq is available (needed for config normalization)
	log_info "Step 2/3: Ensuring jq is installed..."
	install_jq_if_needed
	echo

	# Step 3: Copy Antigravity configs (includes Gemini extension import)
	log_info "Step 3/3: Copying Antigravity CLI configs and importing Gemini extensions..."
	copy_antigravity_configs
	echo

	log_success "Migration complete!"
	echo
	echo "Next steps:"
	echo "  1. Run 'agy' to start Antigravity CLI"
	echo "  2. Check imported plugins: /plugins  (inside agy)"
	echo "  3. Review settings: cat ~/.gemini/antigravity-cli/settings.json"
	echo "  4. Migration guide: https://goo.gle/gemini-cli-migration"
	echo
	echo "Your Gemini CLI configs at ~/.gemini/ are preserved for API-key workflows."
}

migrate_gemini_plugins_to_antigravity() {
	local antigravity_home="$1"

	if ! command -v agy &>/dev/null; then
		log_info "agy not found - skipping Gemini extension import"
		return 0
	fi

	if [ ! -d "$HOME/.gemini" ]; then
		return 0
	fi

	if [ -f "$antigravity_home/import_manifest.json" ]; then
		log_info "Antigravity Gemini import manifest already exists - skipping extension import"
		return 0
	fi

	log_info "Importing Gemini CLI extensions into Antigravity plugins..."
	if execute "agy plugin import gemini"; then
		log_success "Gemini CLI extensions imported into Antigravity plugins"
	else
		log_warning "Gemini extension import failed; source-controlled Antigravity plugin was still installed"
	fi
}

normalize_antigravity_mcp_configs() {
	local antigravity_home="$1"

	if ! command -v jq &>/dev/null; then
		log_warning "jq not found - skipping Antigravity MCP config normalization"
		return 0
	fi

	local config_files=()
	[ -f "$antigravity_home/mcp_config.json" ] && config_files+=("$antigravity_home/mcp_config.json")
	if [ -d "$antigravity_home/plugins" ]; then
		# POSIX: use temp file instead of process substitution
		local _mcp_list
		_mcp_list=$(make_temp_file "antigravity-mcp" "list")
		find "$antigravity_home/plugins" -mindepth 2 -maxdepth 2 -name mcp_config.json -type f 2>/dev/null >"$_mcp_list"
		while IFS= read -r config_file; do
			config_files+=("$config_file")
		done <"$_mcp_list"
		rm -f "$_mcp_list"
	fi

	for config_file in "${config_files[@]}"; do
		local normalized_file
		normalized_file=$(make_temp_file "antigravity-mcp" "json")
		if jq '
			.mcpServers = (
				(.mcpServers // {})
				| if type == "object" then
					with_entries(
						if ((.value | type) == "object" and .value.url? != null and .value.serverUrl? == null) then
							.value.serverUrl = .value.url | del(.value.url)
						else
							.
						end
					)
				else
					{}
				end
			)
		' "$config_file" >"$normalized_file"; then
			execute_quoted cp -p "$normalized_file" "$config_file"
		else
			log_warning "Failed to normalize Antigravity MCP config: $config_file"
		fi
		rm -f "$normalized_file"
	done
}

copy_kilo_configs() {
	local kilo_status
	kilo_status=$(detect_tool --detailed "kilo" "$HOME/.config/kilo") || kilo_status="missing"
	if [ "$kilo_status" = "missing" ]; then
		log_info "Kilo CLI not detected - skipping Kilo config installation"
		return 0
	fi

	log_info "Detected Kilo CLI (via $kilo_status)"
	execute_quoted mkdir -p "$HOME/.config/kilo"
	copy_config_file "$SCRIPT_DIR/configs/kilo/config.json" "$HOME/.config/kilo/" || true
	copy_config_file "$SCRIPT_DIR/configs/kilo/AGENTS.md" "$HOME/.config/kilo/" || true
	# Kilo reads the OpenCode command dirs. Copy onto commands/ without deleting other files.
	copy_opencode_commands "$SCRIPT_DIR/configs/kilo/command" "$HOME/.config/kilo/command"
	copy_opencode_commands "$SCRIPT_DIR/configs/kilo/command" "$HOME/.config/kilo/commands"
	log_success "Kilo CLI configs copied"
}

copy_reasonix_configs() {
	local reasonix_dir
	reasonix_dir=$(get_reasonix_dir)
	local reasonix_status
	reasonix_status=$(detect_tool --detailed "reasonix" "$reasonix_dir") || reasonix_status="missing"
	if [ "$reasonix_status" = "missing" ]; then
		log_info "Reasonix not detected - skipping Reasonix config installation"
		return 0
	fi

	log_info "Detected Reasonix (via $reasonix_status)"
	# Reasonix home is ~/.reasonix on macOS/Linux (%APPDATA%\reasonix on Windows).
	# config.toml is the user-global config; AGENTS.md seeds project memory.
	execute_quoted mkdir -p "$reasonix_dir"
	copy_config_file "$SCRIPT_DIR/configs/reasonix/config.toml" "$reasonix_dir/" || true
	copy_config_file "$SCRIPT_DIR/configs/reasonix/AGENTS.md" "$reasonix_dir/" || true

	if [ -f "$SCRIPT_DIR/configs/reasonix/statusline.sh" ]; then
		copy_config_file "$SCRIPT_DIR/configs/reasonix/statusline.sh" "$reasonix_dir/" || true
		execute_quoted chmod +x "$reasonix_dir/statusline.sh" || true
	fi

	if [ -d "$SCRIPT_DIR/configs/reasonix/hooks" ]; then
		execute_quoted mkdir -p "$reasonix_dir/hooks"
		safe_copy_dir "$SCRIPT_DIR/configs/reasonix/hooks" "$reasonix_dir/hooks"
		for hook_file in "$reasonix_dir/hooks"/*.sh; do
			if [ -f "$hook_file" ]; then
				execute_quoted chmod +x "$hook_file" || true
			fi
		done
	fi

	if [ -d "$SCRIPT_DIR/configs/reasonix/themes" ]; then
		execute_quoted mkdir -p "$reasonix_dir/themes"
		safe_copy_dir "$SCRIPT_DIR/configs/reasonix/themes" "$reasonix_dir/themes"
	fi

	log_success "Reasonix configs copied"
}

# Usage: write_merged_pi_settings <source_settings> <destination_settings> <required_packages>
# Normalize package entries so object-form packages (e.g. {"source":"npm:..."})
# and bare strings both match on their source id.
write_merged_pi_settings() {
	local source_settings="$1"
	local destination_settings="$2"
	local required_packages="$3"
	jq --argjson required "$required_packages" '
		def get_source: if type == "object" then .source else . end;
		(.packages // []) as $packages
		| .packages = (
			reduce $required[] as $req (
				$packages;
				if any(.[]; get_source == ($req | get_source)) then .
				else . + [$req]
				end
			)
		)
	' "$source_settings" >"$destination_settings"
}

# Usage: pi_settings_has_required_packages <pi_settings> <required_packages>
# Checks if the given settings file contains all the required packages.
pi_settings_has_required_packages() {
	local pi_settings="$1"
	local required_packages="$2"
	jq -e --argjson required "$required_packages" '
		def get_source: if type == "object" then .source else . end;
		(.packages // []) as $packages
		| $required
		| all(. as $req | $packages | any(.[]; get_source == ($req | get_source)))
	' "$pi_settings" >/dev/null 2>&1
}

copy_pi_configs() {
	local pi_status
	pi_status=$(detect_tool --detailed "pi" "$HOME/.pi") || pi_status="missing"
	if [ "$pi_status" = "missing" ]; then
		log_info "Pi not detected - skipping Pi config installation"
		return 0
	fi

	log_info "Detected Pi (via $pi_status)"
	execute_quoted mkdir -p "$HOME/.pi/agent"

	local fusion_packages='["npm:@tintinweb/pi-subagents"]'

	if [ ! -f "$HOME/.pi/agent/settings.json" ]; then
		if ! copy_config_file "$SCRIPT_DIR/configs/pi/settings.json" "$HOME/.pi/agent/"; then
			log_error "Failed to install Pi settings.json; Fusion subagent support requires @tintinweb/pi-subagents"
			return 1
		fi
	else
		local pi_settings="$HOME/.pi/agent/settings.json"
		if ! command -v jq >/dev/null 2>&1; then
			log_error "Pi settings.json exists but jq is unavailable; cannot ensure @tintinweb/pi-subagents for Fusion"
			return 1
		elif pi_settings_has_required_packages "$pi_settings" "$fusion_packages"; then
			log_info "Pi settings.json already includes Fusion subagent support"
		elif [ "$DRY_RUN" = true ]; then
			log_info "[DRY RUN] Would add Fusion subagent support to existing Pi settings"
		else
			local merged_settings
			merged_settings=$(execute_quoted mktemp "$HOME/.pi/agent/.settings.json.my-ai-tools.XXXXXX") || return 1
			if execute_quoted write_merged_pi_settings "$pi_settings" "$merged_settings" "$fusion_packages"; then
				if ! pi_settings_has_required_packages "$merged_settings" "$fusion_packages"; then
					log_error "Merged Pi settings are missing required Fusion packages; refusing to install"
					execute_quoted rm -f "$merged_settings"
					return 1
				fi
				if ! execute_quoted mv -f "$merged_settings" "$pi_settings"; then
					execute_quoted rm -f "$merged_settings"
					log_error "Failed to install merged Pi settings with Fusion subagent support"
					return 1
				fi
				log_success "Pi Fusion subagent support added to existing settings"
			else
				log_error "Could not merge Fusion subagent support into existing Pi settings; refusing Fusion executor install"
				execute_quoted rm -f "$merged_settings"
				return 1
			fi
		fi
	fi

	if [ -d "$SCRIPT_DIR/configs/pi/themes" ]; then
		execute_quoted mkdir -p "$HOME/.pi/agent/themes"
		safe_copy_dir "$SCRIPT_DIR/configs/pi/themes" "$HOME/.pi/agent/themes"
	fi

	copy_config_file "$SCRIPT_DIR/configs/pi/AGENTS.md" "$HOME/.pi/agent/" || true

	copy_config_file "$SCRIPT_DIR/configs/pi/mcp.json" "$HOME/.pi/agent/" || true

	copy_config_file "$SCRIPT_DIR/configs/pi/models.json" "$HOME/.pi/agent/" || true
	copy_config_file "$SCRIPT_DIR/configs/pi/config.yml" "$HOME/.pi/agent/" || true
	copy_config_file "$SCRIPT_DIR/configs/pi/config.yaml" "$HOME/.pi/agent/" || true
	copy_config_file "$SCRIPT_DIR/configs/pi/config.json" "$HOME/.pi/agent/" || true

	if [ -d "$SCRIPT_DIR/configs/pi/agents" ]; then
		execute_quoted rm -rf "$HOME/.pi/agent/agents"
		safe_copy_dir "$SCRIPT_DIR/configs/pi/agents" "$HOME/.pi/agent/agents"
		log_success "Pi agents copied"
	fi

	log_success "Pi configs copied"
}
# Pi Roam shares Pi's agent files: AGENTS.md and mcp.json come from configs/pi/
# so the two never drift. Only Roam-only content (prompts/) lives in
# configs/pi-roam/. Skills reach Roam through the skills symlink that
# create_tool_skills_symlinks makes in the family folder.
copy_pi_roam_configs() {
	local roam_dir roam_status
	# Agent files are always in ~/.config/pi; XDG_CONFIG_HOME moves only server/.
	roam_dir="$HOME/.config/pi"
	roam_status=$(detect_tool --detailed "pi-roam" "$HOME/.local/bin/pi-roam") || roam_status="missing"
	if [ "$roam_status" = "missing" ]; then
		log_info "Pi Roam not detected - skipping Pi Roam config installation"
		return 0
	fi

	log_info "Detected Pi Roam (via $roam_status)"
	execute_quoted mkdir -p "$roam_dir"
	copy_config_file "$SCRIPT_DIR/configs/pi/AGENTS.md" "$roam_dir/" || true
	copy_config_file "$SCRIPT_DIR/configs/pi/mcp.json" "$roam_dir/" || true

	# Roam reads only direct *.md files in prompts/. copy_config_file leaves a
	# .bak of a same-named local prompt, and other local prompts stay.
	local prompt
	for prompt in "$SCRIPT_DIR/configs/pi-roam/prompts"/*.md; do
		[ -f "$prompt" ] || continue
		copy_config_file "$prompt" "$roam_dir/prompts/" || true
	done

	log_success "Pi Roam configs copied"
}
copy_omp_configs() {
	local omp_status
	omp_status=$(detect_tool --detailed "omp" "$HOME/.omp") || omp_status="missing"
	if [ "$omp_status" = "missing" ]; then
		log_info "Oh My Pi (omp) not detected - skipping Oh My Pi config installation"
		return 0
	fi

	log_info "Detected Oh My Pi (via $omp_status)"
	execute_quoted mkdir -p "$HOME/.omp/agent"

	if [ -d "$SCRIPT_DIR/configs/omp" ]; then
		copy_config_file "$SCRIPT_DIR/configs/omp/config.yml" "$HOME/.omp/agent/" || true
		if [ -d "$SCRIPT_DIR/configs/omp/themes" ]; then
			execute_quoted mkdir -p "$HOME/.omp/agent/themes"
			safe_copy_dir "$SCRIPT_DIR/configs/omp/themes" "$HOME/.omp/agent/themes"
		fi
		copy_config_file "$SCRIPT_DIR/configs/omp/AGENTS.md" "$HOME/.omp/agent/" || true
		copy_config_file "$SCRIPT_DIR/configs/omp/mcp.json" "$HOME/.omp/agent/" || true
		copy_config_file "$SCRIPT_DIR/configs/omp/models.json" "$HOME/.omp/agent/" || true
		copy_config_file "$SCRIPT_DIR/configs/omp/config.yml" "$HOME/.omp/agent/" || true
		copy_config_file "$SCRIPT_DIR/configs/omp/config.yaml" "$HOME/.omp/agent/" || true
		copy_config_file "$SCRIPT_DIR/configs/omp/config.json" "$HOME/.omp/agent/" || true
		if [ -d "$SCRIPT_DIR/configs/omp/agents" ]; then
			execute_quoted rm -rf "$HOME/.omp/agent/agents"
			safe_copy_dir "$SCRIPT_DIR/configs/omp/agents" "$HOME/.omp/agent/agents"
			log_success "Oh My Pi agents copied"
		fi
	fi

	log_success "Oh My Pi configs copied"
}

copy_zaly_configs() {
	local zaly_dir="$HOME/.config/zaly"
	local zaly_status
	zaly_status=$(detect_tool --detailed "zaly" "$zaly_dir") || zaly_status="missing"
	if [ "$zaly_status" = "missing" ]; then
		log_info "Zaly not detected - skipping Zaly config installation"
		return 0
	fi

	log_info "Detected Zaly (via $zaly_status)"
	execute_quoted mkdir -p "$zaly_dir"

	# Zaly saves project trust, model, and resource choices in config.json,
	# so add the shared MCP servers to an existing file instead of replacing it.
	local repo_config="$SCRIPT_DIR/configs/zaly/config.json"
	local zaly_config="$zaly_dir/config.json"
	if [ ! -f "$zaly_config" ]; then
		copy_config_file "$repo_config" "$zaly_dir/" || log_warning "Failed to install Zaly config.json"
	elif ! command -v jq >/dev/null 2>&1; then
		log_warning "Zaly config.json exists but jq is unavailable; add the shared MCP servers by hand"
	elif [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] Would add shared MCP servers to existing Zaly config.json"
	else
		local merged_config
		merged_config=$(execute_quoted mktemp "$zaly_dir/.config.json.my-ai-tools.XXXXXX") || return 1
		# User-defined servers with the same name win over the repo defaults. Slurp and
		# require one object, so empty input or several values leave the file unchanged.
		if jq -e -s --slurpfile repo "$repo_config" \
			'select(length == 1 and (.[0] | type) == "object") | .[0] | .mcp = ($repo[0].mcp + (.mcp // {}))' \
			"$zaly_config" >"$merged_config" && execute_quoted mv -f "$merged_config" "$zaly_config"; then
			log_success "Shared MCP servers added to existing Zaly config.json"
		else
			execute_quoted rm -f "$merged_config"
			log_warning "Could not merge shared MCP servers into Zaly config.json; left it unchanged"
		fi
	fi

	copy_config_file "$SCRIPT_DIR/configs/zaly/AGENTS.md" "$zaly_dir/" || true

	# Pi's role agents as slash commands. Other user commands stay; a user file with a
	# bundled name is replaced and kept as <name>.md.bak, which Zaly does not load.
	local command_file
	for command_file in "$SCRIPT_DIR/configs/zaly/commands"/*.md; do
		[ -f "$command_file" ] || continue
		# Skip unchanged files so a rerun does not replace the user's .bak with the bundled copy.
		cmp -s "$command_file" "$zaly_dir/commands/$(basename "$command_file")" && continue
		copy_config_file "$command_file" "$zaly_dir/commands/" || true
	done

	log_success "Zaly configs copied"
}

copy_commandcode_configs() {
	local cmd_status
	if is_commandcode_installed; then
		cmd_status="cli"
	elif [ -d "$HOME/.commandcode" ]; then
		cmd_status="config-dir"
	else
		cmd_status="missing"
	fi
	if [ "$cmd_status" = "missing" ]; then
		log_info "Command Code not detected - skipping Command Code config installation"
		return 0
	fi

	log_info "Detected Command Code (via $cmd_status)"
	execute_quoted mkdir -p "$HOME/.commandcode"

	copy_config_file "$SCRIPT_DIR/configs/commandcode/settings.json" "$HOME/.commandcode/" || true
	copy_config_file "$SCRIPT_DIR/configs/commandcode/AGENTS.md" "$HOME/.commandcode/" || true

	if [ -d "$SCRIPT_DIR/configs/commandcode/agents" ]; then
		execute_quoted mkdir -p "$HOME/.commandcode/agents"
		safe_copy_dir "$SCRIPT_DIR/configs/commandcode/agents" "$HOME/.commandcode/agents"
	fi

	if [ -d "$SCRIPT_DIR/configs/commandcode/commands" ]; then
		execute_quoted mkdir -p "$HOME/.commandcode/commands"
		safe_copy_dir "$SCRIPT_DIR/configs/commandcode/commands" "$HOME/.commandcode/commands"
	fi

	if [ -d "$SCRIPT_DIR/configs/commandcode/skills" ]; then
		execute_quoted mkdir -p "$HOME/.commandcode/skills"
		safe_copy_dir "$SCRIPT_DIR/configs/commandcode/skills" "$HOME/.commandcode/skills"
	fi

	if [ -d "$SCRIPT_DIR/configs/commandcode/hooks" ]; then
		execute_quoted mkdir -p "$HOME/.commandcode/hooks"
		safe_copy_dir "$SCRIPT_DIR/configs/commandcode/hooks" "$HOME/.commandcode/hooks"
	fi

	# Copy MCP servers config
	if ! setup_commandcode_mcp_servers; then
		log_warning "Command Code MCP setup failed; continuing with other configs"
	fi

	log_success "Command Code configs copied"
}

copy_copilot_configs() {
	if [ ! -f "$SCRIPT_DIR/configs/copilot/AGENTS.md" ] && [ ! -f "$SCRIPT_DIR/configs/copilot/mcp-config.json" ]; then
		return 0
	fi

	execute_quoted mkdir -p "$HOME/.copilot"

	if [ -f "$SCRIPT_DIR/configs/copilot/AGENTS.md" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/copilot/AGENTS.md" "$HOME/.copilot/copilot-instructions.md"
		log_success "GitHub Copilot CLI configs copied"
	fi

	if [ -f "$SCRIPT_DIR/configs/copilot/mcp-config.json" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/copilot/mcp-config.json" "$HOME/.copilot/mcp-config.json"
		log_success "GitHub Copilot MCP config copied"
	fi

	if [ -d "$SCRIPT_DIR/configs/copilot/agents" ]; then
		execute_quoted rm -rf "$HOME/.copilot/agents"
		safe_copy_dir "$SCRIPT_DIR/configs/copilot/agents" "$HOME/.copilot/agents"
		log_success "GitHub Copilot agents copied"
	fi

	# Also copy to .github/agents/ for workspace-level discovery
	if [ -d "$SCRIPT_DIR/configs/copilot/agents" ]; then
		execute_quoted mkdir -p "$HOME/.github/agents"
		for agent_file in "$SCRIPT_DIR/configs/copilot/agents"/*.agent.md; do
			[ -f "$agent_file" ] || continue
			copy_config_file "$agent_file" "$HOME/.github/agents/" || true
		done
	fi
}

copy_cursor_configs() {
	local cursor_status
	cursor_status=$(detect_tool --detailed "agent" "$HOME/.cursor") || cursor_status="missing"
	if [ "$cursor_status" = "missing" ]; then
		log_info "Cursor not detected - skipping Cursor config installation"
		return 0
	fi

	log_info "Detected Cursor (via $cursor_status)"

	if [ -f "$SCRIPT_DIR/configs/cursor/AGENTS.md" ]; then
		execute_quoted mkdir -p "$HOME/.cursor/rules"
		execute_quoted cp "$SCRIPT_DIR/configs/cursor/AGENTS.md" "$HOME/.cursor/rules/general.mdc"
		log_success "Cursor Agent CLI configs copied"
	fi

	if [ -f "$SCRIPT_DIR/configs/cursor/mcp.json" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/cursor/mcp.json" "$HOME/.cursor/mcp.json"
		log_success "Cursor MCP config copied"
	fi

	if [ -d "$SCRIPT_DIR/configs/cursor/agents" ]; then
		execute_quoted rm -rf "$HOME/.cursor/agents"
		safe_copy_dir "$SCRIPT_DIR/configs/cursor/agents" "$HOME/.cursor/agents"
	fi

	execute_quoted rm -rf "$HOME/.cursor/commands"
	safe_copy_dir "$SCRIPT_DIR/configs/cursor/commands" "$HOME/.cursor/commands"

	log_success "Cursor configs copied"
}

copy_conductor_configs() {
	local conductor_status
	conductor_status=$(detect_tool --detailed "conductor" "$HOME/.conductor" "/Applications/Conductor.app") || conductor_status="missing"
	if [ "$conductor_status" = "missing" ]; then
		log_info "Conductor not detected - skipping Conductor config installation"
		return 0
	fi

	log_info "Detected Conductor (via $conductor_status)"
	execute_quoted mkdir -p "$HOME/.conductor"

	if [ -f "$SCRIPT_DIR/configs/conductor/settings.toml" ]; then
		copy_config_file "$SCRIPT_DIR/configs/conductor/settings.toml" "$HOME/.conductor/"
	fi
	if [ -f "$SCRIPT_DIR/configs/conductor/AGENTS.md" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/conductor/AGENTS.md" "$HOME/.conductor/"
	fi

	log_success "Conductor configs copied"
}

copy_herdr_configs() {
	local herdr_status
	herdr_status=$(detect_tool --detailed "herdr" "$HOME/.config/herdr" "$HOME/.herdr") || herdr_status="missing"
	if [ "$herdr_status" = "missing" ]; then
		log_info "herdr not detected - skipping herdr config installation"
		return 0
	fi

	log_info "Detected herdr (via $herdr_status)"
	execute_quoted mkdir -p "$HOME/.config/herdr"

	copy_config_file "$SCRIPT_DIR/configs/herdr/AGENTS.md" "$HOME/.config/herdr/" || true

	log_success "herdr configs copied"
}

copy_ctx_configs() {
	local ctx_status
	ctx_status=$(detect_tool --detailed "ctx" "$HOME/.ctx") || ctx_status="missing"
	if [ "$ctx_status" = "missing" ]; then
		log_info "ctx not detected - skipping ctx config installation"
		return 0
	fi

	log_info "Detected ctx (via $ctx_status)"
	execute_quoted mkdir -p "$HOME/.ctx"

	copy_config_file "$SCRIPT_DIR/configs/ctx/config.toml" "$HOME/.ctx/" || true

	log_success "ctx configs copied"
}

copy_hunk_configs() {
	local hunk_status
	local hunk_dir="${XDG_CONFIG_HOME:-$HOME/.config}/hunk"
	hunk_status=$(detect_tool --detailed "hunk" "$hunk_dir") || hunk_status="missing"
	if [ "$hunk_status" = "missing" ]; then
		log_info "Hunk not detected - skipping Hunk config installation"
		return 0
	fi

	log_info "Detected Hunk (via $hunk_status)"
	execute_quoted mkdir -p "$hunk_dir" || return 1

	if ! copy_config_file "$SCRIPT_DIR/configs/hunk/config.toml" "$hunk_dir/"; then
		log_error "Failed to copy Hunk config to $hunk_dir"
		return 1
	fi

	log_success "Hunk configs copied"
}

copy_qodercli_configs() {
	local qodercli_status
	qodercli_status=$(detect_tool --detailed "qodercli" "$HOME/.qoder") || qodercli_status="missing"
	if [ "$qodercli_status" = "missing" ]; then
		log_info "Qoder CLI not detected - skipping Qoder CLI config installation"
		return 0
	fi

	log_info "Detected Qoder CLI (via $qodercli_status)"
	execute_quoted mkdir -p "$HOME/.qoder"

	copy_config_file "$SCRIPT_DIR/configs/qodercli/AGENTS.md" "$HOME/.qoder/" || true
	copy_config_file "$SCRIPT_DIR/configs/qodercli/settings.json" "$HOME/.qoder/" || true

	log_success "Qoder CLI configs copied"
}

copy_deepseek_harness_configs() {
	local dsh_home="${DSH_HOME:-$HOME/.dsh}"
	local dsh_status
	dsh_status=$(detect_tool --detailed "dsh" "$dsh_home") || dsh_status="missing"
	if [ "$dsh_status" = "missing" ]; then
		log_info "DeepSeek Harness not detected - skipping DeepSeek Harness config installation"
		return 0
	fi

	log_info "Detected DeepSeek Harness (via $dsh_status)"
	execute_quoted mkdir -p "$dsh_home" || return 1

	local config_file
	for config_file in AGENTS.md settings.yaml cordis.patch.yml; do
		if ! copy_config_file "$SCRIPT_DIR/configs/deepseek-harness/$config_file" "$dsh_home/"; then
			log_error "Failed to copy DeepSeek Harness config: $config_file"
			return 1
		fi
	done

	log_success "DeepSeek Harness configs copied"
}

copy_kiro_configs() {
	local kiro_status
	kiro_status=$(detect_tool --detailed "kiro" "$HOME/.kiro") || kiro_status="missing"
	if [ "$kiro_status" = "missing" ]; then
		log_info "Kiro CLI not detected - skipping Kiro config installation"
		return 0
	fi

	log_info "Detected Kiro CLI (via $kiro_status)"
	# Kiro reads AGENTS.md and settings.json from its config root (~/.kiro/),
	# while structured configs (cli.json, mcp.json) live in a settings/
	# subdirectory to avoid polluting the root. Kiro discovers files in both
	# locations — the split is by config type, not visibility.
	execute_quoted mkdir -p "$HOME/.kiro/settings"

	copy_config_file "$SCRIPT_DIR/configs/kiro/AGENTS.md" "$HOME/.kiro/" || true
	copy_config_file "$SCRIPT_DIR/configs/kiro/settings.json" "$HOME/.kiro/" || true

	# Install agent JSON configs and shared prompts
	if [ -d "$SCRIPT_DIR/configs/kiro/agents" ]; then
		execute_quoted mkdir -p "$HOME/.kiro/agents"
		for agent_file in "$SCRIPT_DIR/configs/kiro/agents"/*.json; do
			[ -f "$agent_file" ] || continue
			copy_config_file "$agent_file" "$HOME/.kiro/agents/" || true
		done
		log_success "Kiro agent configs copied"
	fi
	if [ -d "$SCRIPT_DIR/configs/kiro/shared" ]; then
		execute_quoted rm -rf "$HOME/.kiro/shared"
		safe_copy_dir "$SCRIPT_DIR/configs/kiro/shared" "$HOME/.kiro/shared"
		log_success "Kiro shared prompts copied"
	fi

	# Merge cli.json settings (repo defaults win, user state keys like mcp.loadedBefore are preserved)
	local src_cli="$SCRIPT_DIR/configs/kiro/cli.json"
	local dest_cli="$HOME/.kiro/settings/cli.json"
	if [ -f "$src_cli" ]; then
		if command -v jq &>/dev/null && [ -f "$dest_cli" ]; then
			local merged_cli
			merged_cli=$(make_temp_file "kiro-cli" "json")
			if jq -s '.[0] * .[1]' "$dest_cli" "$src_cli" >"$merged_cli" 2>/dev/null; then
				execute_quoted cp -p "$merged_cli" "$dest_cli"
				log_success "Kiro CLI settings merged"
			fi
			rm -f "$merged_cli"
		else
			copy_config_file "$src_cli" "$HOME/.kiro/settings/" || true
			log_success "Kiro CLI settings installed"
		fi
	fi

	# Merge MCP servers into ~/.kiro/settings/mcp.json (preserving existing entries)
	local src_mcp="$SCRIPT_DIR/configs/kiro/mcp.json"
	local dest_mcp="$HOME/.kiro/settings/mcp.json"
	if [ -f "$src_mcp" ]; then
		if command -v jq &>/dev/null && [ -f "$dest_mcp" ]; then
			log_info "Merging Kiro MCP servers into existing config..."
			local merged_file
			merged_file=$(make_temp_file "kiro-mcp" "json")
			if jq -s '.[0] as $dest | .[1] as $src | ($dest // {}) * ($src // {}) | .mcpServers = (($dest.mcpServers // {}) + ($src.mcpServers // {}))' \
				"$dest_mcp" "$src_mcp" >"$merged_file" 2>/dev/null; then
				execute_quoted cp -p "$merged_file" "$dest_mcp"
				log_success "Kiro MCP servers merged"
			else
				log_warning "Failed to merge Kiro MCP config"
			fi
			rm -f "$merged_file"
		else
			copy_config_file "$src_mcp" "$HOME/.kiro/settings/" || true
			log_success "Kiro MCP config installed"
		fi
	fi

	log_success "Kiro CLI configs copied"
}

copy_delta_configs() {
	local delta_settings_dir
	delta_settings_dir=$(get_delta_settings_dir)
	local delta_status
	delta_status="missing"
	if [ -d "$delta_settings_dir" ]; then
		delta_status="directory"
	elif [ -d "$HOME/.local/delta.app" ] || [ -d "/Applications/Delta.app" ]; then
		delta_status="application"
	else
		log_info "Delta not detected - skipping Delta config installation"
		return 0
	fi

	log_info "Detected Delta (via $delta_status)"
	if ! copy_config_file "$SCRIPT_DIR/configs/delta/settings.json" "$delta_settings_dir/"; then
		log_error "Failed to copy Delta settings"
		return 1
	fi
	if ! copy_config_file "$SCRIPT_DIR/configs/delta/AGENTS.md" "$HOME/.config/delta/"; then
		log_error "Failed to copy Delta personal rules"
		return 1
	fi

	log_success "Delta configs copied"
}

copy_codiff_configs() {
	log_info "Copying Codiff configs..."
	execute_quoted mkdir -p "$HOME/.codiff"

	if [ -f "$SCRIPT_DIR/configs/codiff/codiff.jsonc" ]; then
		if [ -f "$HOME/.codiff/codiff.jsonc" ]; then
			log_info "Backing up existing Codiff config and replacing..."
		fi
		copy_config_file "$SCRIPT_DIR/configs/codiff/codiff.jsonc" "$HOME/.codiff/" || true
		log_success "Codiff config copied"
	fi

	log_success "Codiff configs copied"
}

copy_devin_configs() {
	local devin_status
	devin_status=$(detect_tool --detailed "devin" "$HOME/.config/devin") || devin_status="missing"
	if [ "$devin_status" = "missing" ]; then
		log_info "Devin CLI not detected - skipping Devin config installation"
		return 0
	fi

	log_info "Detected Devin CLI (via $devin_status)"
	execute_quoted mkdir -p "$HOME/.config/devin"

	copy_config_file "$SCRIPT_DIR/configs/devin/AGENTS.md" "$HOME/.config/devin/" || true
	copy_config_file "$SCRIPT_DIR/configs/devin/config.json" "$HOME/.config/devin/" || true

	log_success "Devin CLI configs copied"
}

copy_factory_configs() {
	local factory_status
	factory_status=$(detect_tool --detailed "droid" "$HOME/.factory") || factory_status="missing"
	if [ "$factory_status" = "missing" ]; then
		log_info "Factory Droid not detected - skipping Factory Droid config installation"
		return 0
	fi

	log_info "Detected Factory Droid (via $factory_status)"
	execute_quoted mkdir -p "$HOME/.factory/droids"

	copy_config_file "$SCRIPT_DIR/configs/factory/AGENTS.md" "$HOME/.factory/" || true
	copy_config_file "$SCRIPT_DIR/configs/factory/mcp.json" "$HOME/.factory/" || true
	copy_config_file "$SCRIPT_DIR/configs/factory/settings.json" "$HOME/.factory/" || true

	copy_config_file "$SCRIPT_DIR/configs/factory/config.json" "$HOME/.factory/" || true

	if [ -d "$SCRIPT_DIR/configs/factory/droids" ] && [ -n "$(ls -A "$SCRIPT_DIR/configs/factory/droids" 2>/dev/null)" ]; then
		safe_copy_dir "$SCRIPT_DIR/configs/factory/droids" "$HOME/.factory/droids"
	fi

	log_success "Factory Droid configs copied"
}

copy_orca_configs() {
	local orca_home="$HOME/Library/Application Support/orca"
	local source_hooks="$SCRIPT_DIR/configs/orca/agent-hooks"

	if [ ! -d "$source_hooks" ]; then
		return 0
	fi

	if [ ! -d "$orca_home" ]; then
		log_info "Orca config directory not found - skipping Orca hook installation"
		return 0
	fi

	log_info "Detected Orca config directory"
	execute_quoted mkdir -p "$orca_home/agent-hooks"
	safe_copy_dir "$source_hooks" "$orca_home/agent-hooks"
	for hook_file in "$orca_home/agent-hooks"/*.sh; do
		[ -f "$hook_file" ] || continue
		execute_quoted chmod +x "$hook_file"
	done

	log_success "Orca agent hooks copied"
}

copy_cline_configs() {
	local cline_status
	cline_status=$(detect_tool --detailed "cline" "$HOME/.cline") || cline_status="missing"
	if [ "$cline_status" = "missing" ]; then
		log_info "Cline not detected - skipping Cline config installation"
		return 0
	fi

	log_info "Detected Cline (via $cline_status)"
	execute_quoted mkdir -p "$HOME/.cline/data/settings"
	execute_quoted mkdir -p "$HOME/.cline/kanban"

	if [ -f "$SCRIPT_DIR/configs/cline/mcp-settings.json" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/cline/mcp-settings.json" "$HOME/.cline/data/settings/cline_mcp_settings.json"
		log_success "Cline MCP settings copied"
	fi

	copy_config_file "$SCRIPT_DIR/configs/cline/models.json" "$HOME/.cline/data/settings" || true
	copy_config_file "$SCRIPT_DIR/configs/cline/providers.json" "$HOME/.cline/data/settings" || true

	# Copy kanban file back as config.json (Cline expects this filename)
	if [ -f "$SCRIPT_DIR/configs/cline/kanban-config.json" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/cline/kanban-config.json" "$HOME/.cline/kanban/config.json"
		log_success "Cline kanban config copied"
	fi

	# Install global agent instructions (AGENTS.md)
	# Cline reads global rules from ~/.cline/rules/ and ~/.agents/AGENTS.md
	if [ -f "$SCRIPT_DIR/configs/cline/AGENTS.md" ]; then
		execute_quoted mkdir -p "$HOME/.cline/rules"
		execute_quoted cp "$SCRIPT_DIR/configs/cline/AGENTS.md" "$HOME/.cline/rules/01-guidelines.md"
		log_success "Cline global rules copied to ~/.cline/rules/"

		# Also publish to the cross-tool global location (~/.agents/AGENTS.md)
		# Cline reads this via resolveGlobalAgentsRulesPath(); shared with other AGENTS.md tools
		execute_quoted mkdir -p "$HOME/.agents"
		execute_quoted cp "$SCRIPT_DIR/configs/cline/AGENTS.md" "$HOME/.agents/AGENTS.md"
		log_success "Cline global AGENTS.md copied to ~/.agents/AGENTS.md"
	fi

	# Copy Cline-specific skills (complement the universal ~/.agents/skills/ directory)
	# These skills are Cline-tailored variants and are discovered via ~/.cline/skills/ search path
	if [ -d "$SCRIPT_DIR/configs/cline/skills" ]; then
		execute_quoted mkdir -p "$HOME/.cline/skills"
		for skill_dir in "$SCRIPT_DIR/configs/cline/skills"/*; do
			if [ -d "$skill_dir" ]; then
				local skill_name
				skill_name=$(basename "$skill_dir")
				execute_quoted rm -rf "$HOME/.cline/skills/$skill_name"
				safe_copy_dir "$skill_dir" "$HOME/.cline/skills/$skill_name"
			fi
		done
		log_success "Cline-specific skills copied"
	fi

	# Copy hooks (SDK plugin files and shell hooks)
	if [ -d "$SCRIPT_DIR/configs/cline/hooks" ]; then
		execute_quoted mkdir -p "$HOME/.cline/hooks"
		safe_copy_dir "$SCRIPT_DIR/configs/cline/hooks" "$HOME/.cline/hooks"
		log_success "Cline hooks copied"
	fi

	log_success "Cline configs copied"
}

copy_best_practices() {
	execute_quoted mkdir -p "$HOME/.ai-tools"
	execute_quoted cp "$SCRIPT_DIR/configs/best-practices.md" "$HOME/.ai-tools/"
	log_success "Best practices copied to ~/.ai-tools/"
	execute_quoted cp "$SCRIPT_DIR/configs/git-guidelines.md" "$HOME/.ai-tools/"
	log_success "Git guidelines copied to ~/.ai-tools/"
	execute_quoted cp "$SCRIPT_DIR/configs/agent-memory-guidelines.md" "$HOME/.ai-tools/agent-memory.md"
	log_success "Agent memory guidelines copied to ~/.ai-tools/"
	execute_quoted cp "$SCRIPT_DIR/configs/fable-guide.md" "$HOME/.ai-tools/"
	log_success "Fable guide copied to ~/.ai-tools/"

	if [ -f "$SCRIPT_DIR/MEMORY.md" ]; then
		execute_quoted cp "$SCRIPT_DIR/MEMORY.md" "$HOME/.ai-tools/"
		log_success "MEMORY.md copied to ~/.ai-tools/"
	fi

	if [ -f "$SCRIPT_DIR/configs/implementation-notes-guidelines.md" ]; then
		execute_quoted cp "$SCRIPT_DIR/configs/implementation-notes-guidelines.md" "$HOME/.ai-tools/implementation-notes.md"
		log_success "Implementation notes copied to ~/.ai-tools/implementation-notes.md"
	fi
}

# Check if Claude CLI supports plugin marketplace functionality
check_marketplace_support() {
	if ! command -v claude &>/dev/null; then
		log_error "Claude Code CLI not found"
		return 1
	fi

	if ! claude plugin --help &>/dev/null; then
		log_warning "Claude CLI does not support plugin commands"
		return 1
	fi

	if ! claude plugin list &>/dev/null; then
		log_warning "Unable to list plugins. Plugin marketplace may not be available"
		return 1
	fi

	return 0
}

# Attempt to add marketplace repository and verify accessibility
try_add_marketplace_repo() {
	local marketplace_repo="$1"

	# Extract owner/repo format
	local owner_repo=""
	if [[ "$marketplace_repo" == *"/"* ]] && [[ "$marketplace_repo" != /* ]]; then
		owner_repo="$marketplace_repo"
	else
		return 0
	fi

	# The add clones the marketplace into ~/.claude/plugins, so a dry run must
	# skip it; the caller's execute already logs the planned add.
	[ "$DRY_RUN" = true ] && return 0

	if claude plugin marketplace add "$owner_repo" 2>/dev/null; then
		return 0
	else
		log_warning "Marketplace repository '$owner_repo' may not be accessible"
		return 1
	fi
}

# Helper: Install remote skills using bunx/npx skills add
install_remote_skills() {
	log_info "Installing community skills from jellydn/my-ai-tools repository..."

	local script_runner
	script_runner=$(_detect_script_runner)

	if [ -z "$script_runner" ]; then
		log_error "No script runner found (bunx or npx). Please install Bun or Node.js to use remote skill installation."
		install_local_skills
		return 0
	fi

	log_info "Using script runner: $script_runner"

	if [ "${YES_TO_ALL:-false}" = "true" ] || [ ! -t 0 ]; then
		execute "$script_runner skills add jellydn/my-ai-tools --yes --global --agent claude-code"
	else
		execute "$script_runner skills add jellydn/my-ai-tools --global --agent claude-code"
	fi
	log_success "Remote skills installed successfully"
}

# Helper: Install recommended community skills from recommend-skills.json
install_recommended_skills() {
	log_info "Checking for recommended community skills..."

	local script_runner
	script_runner=$(_detect_script_runner)

	if [ -z "$script_runner" ]; then
		log_warning "No script runner found (bunx or npx), skipping recommended skills"
		return 0
	fi

	if [ ! -f "$SCRIPT_DIR/configs/recommend-skills.json" ]; then
		log_info "No recommended skills config found, skipping"
		return 0
	fi

	# Extract all skills in a single jq call for efficiency
	local skill_count=0
	local skills_data
	skills_data=$(jq -r '.recommended_skills[] | [.repo, .description, .skill // ""] | @tsv' "$SCRIPT_DIR/configs/recommend-skills.json" 2>/dev/null)

	if [ -z "$skills_data" ]; then
		log_info "No recommended skills found in config"
		return 0
	fi

	skill_count=$(jq '.recommended_skills | length' "$SCRIPT_DIR/configs/recommend-skills.json")
	log_info "Found $skill_count recommended skill(s)"

	# In interactive mode: prompt for all skills.
	# In -y mode: limit to top 3 to avoid installing too much by default.
	local max_installs="$skill_count"
	[ "$YES_TO_ALL" = true ] && max_installs=3

	local install_count=0
	# Use FD 3 to feed the loop so stdin stays attached to the terminal.
	# Otherwise interactive prompts inside the loop (prompt_yn, `skills add`
	# selection menu) would read from the heredoc instead of the user.
	while IFS=$'\t' read -r repo description skill <&3; do
		if [ "$install_count" -ge "$max_installs" ]; then
			[ "$YES_TO_ALL" = true ] && log_info "Reached maximum recommended skills for -y mode ($max_installs), skipping remaining"
			break
		fi

		local skill_suffix=""
		[ -n "$skill" ] && skill_suffix="/$skill"

		log_info "  - $repo${skill_suffix}: $description"
		install_single_recommended_skill "$repo" "$skill" "$skill_suffix"
		install_count=$((install_count + 1))
	done 3<<<"$skills_data"

	log_success "Recommended skills check complete"
}

install_single_recommended_skill() {
	local repo="$1"
	local skill="$2"
	local skill_suffix="$3"

	local script_runner
	script_runner=$(_detect_script_runner)

	if [ -z "$script_runner" ]; then
		log_warning "No script runner available for installing $repo${skill_suffix}"
		return 1
	fi

	if [ "$YES_TO_ALL" = true ] || [ ! -t 0 ]; then
		if [ -n "$skill" ]; then
			execute "$script_runner skills add '$repo' --skill '$skill' --yes --global --agent claude-code" 2>/dev/null && log_success "Installed: $repo${skill_suffix}" || log_info "Skipped: $repo${skill_suffix}"
		else
			execute "$script_runner skills add '$repo' --yes --global --agent claude-code" 2>/dev/null && log_success "Installed: $repo" || log_info "Skipped: $repo"
		fi
	elif [ -t 0 ]; then
		if prompt_yn "Install $repo${skill_suffix}"; then
			if [ -n "$skill" ]; then
				execute "$script_runner skills add '$repo' --skill '$skill' --global --agent claude-code" 2>/dev/null && log_success "Installed: $repo${skill_suffix}" || log_warning "Failed to install: $repo${skill_suffix}"
			else
				execute "$script_runner skills add '$repo' --global --agent claude-code" 2>/dev/null && log_success "Installed: $repo" || log_warning "Failed to install: $repo"
			fi
		else
			log_info "Skipped: $repo${skill_suffix}"
		fi
	fi
}

# Helper: Check if a skill is in the remote/universal skills list
is_remote_skill() {
	case "$1" in
	plannotator-setup-goal | prd | ralph | qmd-knowledge | codemap | adr | handoffs | pickup | pr-review | slop | tdd | commit-atomic | draft-pull-request | security-audit)
		return 0
		;;
	*)
		return 1
		;;
	esac
}

# Helper: Install CLI dependency for community plugins
install_cli_dependency() {
	local name="$1"

	case "$name" in
	plannotator | plannotator-copilot | plannotator-droid)
		install_plannotator_if_needed
		;;
	qmd-knowledge)
		handle_qmd_installation_if_needed
		;;
	worktrunk)
		if command -v wt &>/dev/null || ! command -v brew &>/dev/null; then
			return 0
		fi
		log_info "Installing Worktrunk CLI via Homebrew..."
		if execute "brew install worktrunk"; then
			execute "wt config shell install" || log_warning "Worktrunk shell config failed"
		else
			log_warning "Worktrunk installation failed"
		fi
		;;
	esac
}

enable_plugins() {
	# Define plugins
	official_plugins=(
		"typescript-lsp@claude-plugins-official"
		"pyright-lsp@claude-plugins-official"
		"context7@claude-plugins-official"
		"frontend-design@claude-plugins-official"
		"learning-output-style@claude-plugins-official"
		"swift-lsp@claude-plugins-official"
		"lua-lsp@claude-plugins-official"
		"code-simplifier@claude-plugins-official"
		"rust-analyzer-lsp@claude-plugins-official"
		"claude-md-management@claude-plugins-official"
	)

	# Community plugins: "name|plugin_spec|marketplace_repo|cli_tool"
	community_plugins=(
		"caveman|caveman@caveman|JuliusBrussee/caveman|claude"
		"plannotator|plannotator@plannotator|backnotprop/plannotator|claude"
		"plannotator-copilot|plannotator-copilot@plannotator|backnotprop/plannotator|copilot"
		"plannotator-droid|plannotator@plannotator|https://github.com/backnotprop/plannotator|droid"
		"plannotator-setup-goal|plannotator-setup-goal@my-ai-tools|$SCRIPT_DIR|claude"
		"prd|prd@my-ai-tools|$SCRIPT_DIR|claude"
		"ralph|ralph@my-ai-tools|$SCRIPT_DIR|claude"
		"qmd-knowledge|qmd-knowledge@my-ai-tools|$SCRIPT_DIR|claude"
		"codemap|codemap@my-ai-tools|$SCRIPT_DIR|claude"
		"commit-atomic|commit-atomic@my-ai-tools|$SCRIPT_DIR|claude"
		"draft-pull-request|draft-pull-request@my-ai-tools|$SCRIPT_DIR|claude"
		"security-audit|security-audit@my-ai-tools|$SCRIPT_DIR|claude"
		"claude-hud|claude-hud@claude-hud|jarrodwatts/claude-hud|claude"
		"worktrunk|worktrunk@worktrunk|max-sixty/worktrunk|claude"
		"openai-codex|codex@openai-codex|openai/codex-plugin-cc|claude"
	)

	# Define the catalog before filtering, so explicitly selected Copilot and
	# Droid plugins still work without selecting or invoking Claude.
	if ! tool_allowed claude; then
		install_local_skills
		install_local_community_plugins
		return 0
	fi
	log_info "Installing Claude Code plugins..."

	MARKETPLACE_AVAILABLE=false
	if check_marketplace_support; then
		MARKETPLACE_AVAILABLE=true
	else
		log_warning "Claude plugin marketplace is not available"
		log_info "Note: Skills can still be installed remotely using bunx/npx skills add command"
	fi

	determine_skill_install_source

	if ! command -v claude &>/dev/null; then
		handle_no_claude_cli
		install_local_community_plugins
		return 0
	fi

	install_plugins_if_marketplace_available

	install_recommended_skills
}

determine_skill_install_source() {
	if [ "${YES_TO_ALL:-false}" = "true" ]; then
		SKILL_INSTALL_SOURCE="local"
	elif [ -t 0 ]; then
		log_info "How would you like to install community skills?"
		printf "1) Local (from skills folder) 2) Remote (from jellydn/my-ai-tools using bunx/npx skills) [1/2]: "
		read -r REPLY
		echo
		case "$REPLY" in
		2) SKILL_INSTALL_SOURCE="remote" ;;
		*) SKILL_INSTALL_SOURCE="local" ;;
		esac
	else
		SKILL_INSTALL_SOURCE="local"
	fi
}

handle_no_claude_cli() {
	log_warning "Claude Code not installed - skipping official marketplace plugin installation"
	log_info "Note: Community skills can still be installed without Claude CLI"

	if [ "$SKILL_INSTALL_SOURCE" = "local" ]; then
		install_local_skills
	else
		install_remote_skills
	fi
	log_success "Community skills installation complete"
	install_recommended_skills
}

install_plugins_if_marketplace_available() {
	if [ "${MARKETPLACE_AVAILABLE:-false}" = "false" ]; then
		log_info "Skipping official marketplace plugins (claude plugin command unavailable)"
	else
		install_official_plugins
	fi

	install_community_skills

	log_success "Claude Code plugins/skills installation complete"
	log_info "IMPORTANT: Restart Claude Code for plugins to take effect"
}

install_official_plugins() {
	log_info "Adding official plugins marketplace..."
	if ! execute "claude plugin marketplace add 'anthropics/claude-plugins-official' 2>/dev/null"; then
		log_info "Official plugins marketplace may already be added"
	fi

	if ! try_add_marketplace_repo "anthropics/claude-plugins-official"; then
		log_warning "Official plugins marketplace may not be accessible"
		MARKETPLACE_AVAILABLE=false
		return 0
	fi

	if [ "${MARKETPLACE_AVAILABLE:-false}" = "false" ]; then
		return 0
	fi

	log_info "Installing official plugins..."
	if [ -t 0 ]; then
		for plugin in "${official_plugins[@]}"; do
			install_plugin "$plugin"
		done
	else
		install_official_plugins_parallel
	fi
}

install_official_plugins_parallel() {
	log_info "Installing plugins in parallel..."
	if [ "$DRY_RUN" = true ]; then
		for plugin in "${official_plugins[@]}"; do
			log_info "[DRY RUN] Would install $plugin"
		done
		return 0
	fi
	local pids=()

	for plugin in "${official_plugins[@]}"; do
		(
			setup_tmpdir
			if execute "claude plugin install '$plugin' 2>/dev/null"; then
				log_success "$plugin installed"
			else
				log_warning "$plugin may already be installed"
			fi
		) &
		pids+=($!)
	done

	for pid in "${pids[@]}"; do
		wait "$pid" 2>/dev/null || true
	done
	log_success "Official plugins installation complete"
}

install_plugin() {
	local plugin="$1"

	if [ "$YES_TO_ALL" = true ]; then
		setup_tmpdir
		execute "claude plugin install '$plugin' 2>/dev/null" || log_warning "$plugin install failed (may already be installed)"
	elif [ -t 0 ]; then
		if prompt_yn "Install $plugin"; then
			setup_tmpdir
			execute "claude plugin install '$plugin' && log_success '$plugin installed' || log_warning '$plugin install failed (may already be installed)'"
		fi
	else
		setup_tmpdir
		execute "claude plugin install '$plugin' 2>/dev/null" || log_warning "$plugin install failed (may already be installed)"
	fi
}

install_community_skills() {
	if [ "$SKILL_INSTALL_SOURCE" = "local" ]; then
		log_info "Installing community skills from local skills folder..."
		install_local_skills
		install_local_community_plugins
	else
		install_remote_skills
		install_local_community_plugins
	fi
}

install_local_community_plugins() {
	for plugin_entry in "${community_plugins[@]}"; do
		local name plugin_spec marketplace_repo cli_tool
		name="${plugin_entry%%|*}"

		# Skip remote skills - they're installed from local skills folder or bunx/npx
		is_remote_skill "$name" && continue

		local rest="${plugin_entry#*|}"
		plugin_spec="${rest%%|*}"
		local rest2="${rest#*|}"
		marketplace_repo="${rest2%%|*}"
		cli_tool="${rest2##*|}"

		local tool_key="$cli_tool"
		[ "$tool_key" != droid ] || tool_key=factory
		if ! tool_allowed "$tool_key"; then
			log_info "Skipping $name plugin ($tool_key agent not selected)"
			continue
		fi
		if ! command -v "$cli_tool" &>/dev/null; then
			log_info "Skipping $name ($cli_tool CLI not found)"
			continue
		fi

		install_community_plugin "$name" "$plugin_spec" "$marketplace_repo" "$cli_tool"
	done
}

install_community_plugin() {
	local name="$1"
	local plugin_spec="$2"
	local marketplace_repo="$3"
	local cli_tool="${4:-claude}"

	if [ "$YES_TO_ALL" = true ] || [ ! -t 0 ]; then
		install_community_plugin_non_interactive "$name" "$plugin_spec" "$marketplace_repo" "$cli_tool"
	elif [ -t 0 ]; then
		install_community_plugin_interactive "$name" "$plugin_spec" "$marketplace_repo" "$cli_tool"
	fi
}

install_community_plugin_non_interactive() {
	local name="$1"
	local plugin_spec="$2"
	local marketplace_repo="$3"
	local cli_tool="$4"

	if ! command -v "$cli_tool" &>/dev/null; then
		log_info "Skipping $name plugin ($cli_tool CLI not installed)"
		return 0
	fi

	install_cli_dependency "$name" || return 1

	setup_tmpdir
	execute "$cli_tool plugin marketplace add '$marketplace_repo' 2>/dev/null || true"
	cleanup_plugin_cache "$cli_tool" "$name"
	if ! execute "$cli_tool plugin install '$plugin_spec' 2>/dev/null"; then
		log_warning "$name plugin install failed (may already be installed)"
	fi
}

install_community_plugin_interactive() {
	local name="$1"
	local plugin_spec="$2"
	local marketplace_repo="$3"
	local cli_tool="$4"

	if ! command -v "$cli_tool" &>/dev/null; then
		log_info "Skipping $name plugin ($cli_tool CLI not installed)"
		return 0
	fi

	if ! prompt_yn "Install $name"; then
		return 0
	fi

	install_cli_dependency "$name" || return 1

	setup_tmpdir
	if ! execute "$cli_tool plugin marketplace add '$marketplace_repo' 2>/dev/null"; then
		log_info "Marketplace $marketplace_repo may already be added"
	fi
	cleanup_plugin_cache "$cli_tool" "$name"
	if execute "$cli_tool plugin install '$plugin_spec' 2>/dev/null"; then
		log_success "$name installed"
	else
		log_warning "$name install failed (may already be installed)"
	fi
}

install_local_skills() {
	if [ ! -d "$SCRIPT_DIR/skills" ]; then
		log_info "skills folder not found, skipping local skills"
		return 0
	fi

	log_info "Installing skills to universal directory..."

	# Universal skills directory - used by all modern AI tools
	local UNIVERSAL_SKILLS_DIR="$HOME/.agents/skills"

	# Prepare and clean up managed skills
	prepare_universal_skills_dir "$UNIVERSAL_SKILLS_DIR"

	# Copy all skills to universal directory
	for skill_dir in "$SCRIPT_DIR/skills"/*; do
		if [ ! -d "$skill_dir" ]; then
			continue
		fi

		local skill_name
		skill_name=$(basename "$skill_dir")

		copy_skill_to_universal "$skill_name" "$skill_dir" "$UNIVERSAL_SKILLS_DIR"
	done

	log_success "Skills installed to universal directory: $UNIVERSAL_SKILLS_DIR"
	log_info "This directory is automatically used by: Claude, OpenCode, Amp, Codex, Kimi Code, Gemini, Antigravity, Cursor, Pi, Zaly, Command Code, Grok, MiMo-Code, Cline, and more"

	# Create symlinks from tool-specific directories to universal directory
	create_tool_skills_symlinks "$UNIVERSAL_SKILLS_DIR"
}

# Create symlinks from tool-specific skills directories to universal directory
create_tool_skills_symlinks() {
	local universal_dir="$1"

	# Define tool-specific skills directories that should symlink to universal
	local tool_dirs=(
		"claude:$HOME/.claude/skills"
		"opencode:$HOME/.config/opencode/skills"
		"gemini:$HOME/.gemini/skills"
		"pi:$HOME/.pi/skills"
		"pi-roam:$HOME/.config/pi/skills"
		"omp:$HOME/.omp/skills"
		"cursor:$HOME/.cursor/skills"
		"amp:$HOME/.config/amp/skills"
		"codex:$HOME/.codex/skills"
		"kimi_code:$HOME/.kimi-code/skills"
		"commandcode:$HOME/.commandcode/skills"
		"mimo:$HOME/.config/mimocode/skills"
		"cline:$HOME/.cline/skills"
	)

	local entry tool_dir
	for entry in "${tool_dirs[@]}"; do
		tool_allowed "${entry%%:*}" || continue
		tool_dir="${entry#*:}"
		# Skip if the parent directory doesn't exist (tool not installed)
		local parent_dir
		parent_dir=$(dirname "$tool_dir")
		if [ ! -d "$parent_dir" ]; then
			continue
		fi

		# Create parent directory if needed
		execute_quoted mkdir -p "$parent_dir"

		# Git Bash can emulate directory symlinks by copying. Refresh in place
		# instead of backing up that copy on every rerun; retain custom skills.
		if [ "${IS_WINDOWS:-false}" = true ] && [ ! -L "$tool_dir" ]; then
			execute_quoted mkdir -p "$tool_dir"
			safe_copy_dir "$universal_dir" "$tool_dir"
			continue
		fi
		# Remove existing directory/symlink if it exists
		if [ -e "$tool_dir" ] || [ -L "$tool_dir" ]; then
			# Check if it's already correctly symlinked (handle trailing slash variations)
			if [ -L "$tool_dir" ]; then
				local link_target
				link_target=$(readlink "$tool_dir")
				# Normalize paths: remove trailing slashes for comparison
				local normalized_target="${link_target%/}"
				local normalized_universal="${universal_dir%/}"
				if [ "$normalized_target" = "$normalized_universal" ]; then
					continue
				fi
			fi
			# Back up existing non-symlink directory to central backup location
			# (outside tool config to avoid skill conflicts from duplicate scanning)
			if [ -d "$tool_dir" ] && [ ! -L "$tool_dir" ]; then
				local tool_name
				tool_name=$(basename "$(dirname "$tool_dir")")
				local backup_dir
				backup_dir="$HOME/.my-ai-tools-backups/skills/${tool_name}.skills.backup.$(date +%Y%m%d%H%M%S).$$"
				execute_quoted mkdir -p "$(dirname "$backup_dir")"
				execute_quoted mv "$tool_dir" "$backup_dir"
				log_info "Backed up existing skills directory to: $backup_dir"
			else
				execute_quoted rm -rf "$tool_dir"
			fi
		fi

		# Create symlink to universal directory
		execute_quoted ln -s "$universal_dir" "$tool_dir"
		log_success "Created skills symlink: $tool_dir -> ~/.agents/skills"
	done
}

# Prepare universal skills directory - cleans up managed skills
prepare_universal_skills_dir() {
	local dir="$1"
	local managed_marker=".my-ai-tools-managed"

	execute_quoted mkdir -p "$dir"

	# Clean up managed skills from universal directory
	if [ -d "$dir" ]; then
		for existing_skill in "$dir"/*; do
			[ -d "$existing_skill" ] || continue
			local existing_name
			existing_name=$(basename "$existing_skill")

			# Check if this is a managed skill (from our repo)
			if [ -f "$existing_skill/$managed_marker" ] || [ -d "$SCRIPT_DIR/skills/$existing_name" ]; then
				execute_quoted rm -rf "$existing_skill"
				log_info "Updated managed skill in universal directory: $existing_name"
			fi
		done
	fi
}

# Copy skill to universal directory
copy_skill_to_universal() {
	local skill_name="$1"
	local skill_dir="$2"
	local universal_dir="$3"
	local managed_marker=".my-ai-tools-managed"

	safe_copy_dir "$skill_dir" "$universal_dir/$skill_name"
	execute_quoted touch "$universal_dir/$skill_name/$managed_marker"
	log_success "Copied $skill_name to universal skills directory"
}

# Dependencies of the bundled agent integrations, not standalone defaults.
# The shared MCP set is context7, sequential-thinking, qmd, codebase-memory-mcp,
# fff, react-grab-mcp, logpilot, agentmemory, sem, and ctx. npx servers need no
# binary install. user-memory stays opt-in.
install_integration_dependencies() {
	local tool needs_shared_mcp=false needs_ctx=false needs_plannotator=false
	for tool in amp pi zaly codex opencode claude grok; do
		tool_allowed "$tool" || continue
		needs_shared_mcp=true
		needs_ctx=true
		[ "$tool" != codex ] || needs_plannotator=true
	done
	if [ "$needs_shared_mcp" = true ]; then
		log_info "Integration dependency: qmd for selected agents' qmd MCP"
		handle_qmd_installation_if_needed
		log_info "Integration dependency: fff-mcp for selected agents' fff MCP"
		handle_fff_mcp_installation_if_needed
		log_info "Integration dependency: logpilot for selected agents' logpilot MCP"
		handle_logpilot_installation_if_needed
		log_info "Integration dependency: sem for selected agents' sem MCP"
		handle_sem_installation_if_needed
		log_info "Integration dependency: codebase-memory-mcp for selected agents' codebase-memory MCP"
		handle_codebase_memory_mcp_installation_if_needed
	fi
	if [ "$needs_ctx" = true ]; then
		log_info "Integration dependency: ctx for selected agents' ctx MCP (no history import)"
		CTX_INSTALL_NO_SETUP=1 install_ctx
	fi
	if [ "$needs_plannotator" = true ]; then
		log_info "Integration dependency: Plannotator for selected Codex hooks/inbox MCP"
		install_plannotator_if_needed
	fi
}

main() {
	# --migrate-gemini: lightweight migration-only path (no Node/Bun required)
	if [ "$MIGRATE_GEMINI" = true ]; then
		preflight_check
		echo
		install_jq_if_needed
		echo
		migrate_gemini_to_antigravity
		exit 0
	fi

	echo "╔══════════════════════════════════════════════════════════════════════╗"
	echo "║                        AI Tools Setup                                ║"
	echo "║  Claude • OpenCode • fx • Amp • CCS • Codex • Kimi Code • Gemini     ║"
	echo "║  Muse • Antigravity • Pi • Kilo • Copilot • Cursor • Command Code    ║"
	echo "║  Factory Droid • Cline • Grok • MiMo-Code • herdr                    ║"
	echo "║  Qoder CLI • DeepSeek Harness • Kiro • Delta • Codiff • Hunk         ║"
	echo "║  Devin • ctx • Reasonix • Zaly                                       ║"
	echo "╚══════════════════════════════════════════════════════════════════════╝"
	echo

	if [ "$DRY_RUN" = true ]; then
		log_warning "DRY RUN MODE - No changes will be made"
		echo
	fi

	preflight_check
	echo

	check_prerequisites
	echo

	if [ "$WITH_INTEGRATIONS" = true ]; then backup_configs; fi

	run_install_sequence

	if [ "$WITH_INTEGRATIONS" = true ]; then
		install_integration_dependencies
		copy_configurations
		enable_plugins
	else
		log_info "Skipping optional configurations and integrations; existing user configuration is unchanged."
		log_info "Opt in with --with-integrations; add tools with --with-tools=fx,cursor (or other catalog names)."
	fi

	if [ "${#FAILED_OPTIONAL_TOOLS[@]}" -gt 0 ]; then
		log_warning "Setup complete with optional components skipped."
		log_warning "Failed/skipped optional components: ${FAILED_OPTIONAL_TOOLS[*]}"
		log_info "Their configurations were skipped. Review errors above and rerun setup to retry."
		return 0
	fi
	log_success "Setup complete!"
	if [ "$YES_TO_ALL" = true ] && [ "$WITH_INTEGRATIONS" != true ]; then
		log_info "Default CLIs installed. No bundled integrations were enabled."
		return 0
	fi
	if [ "$YES_TO_ALL" = true ]; then
		log_info "Core agents, shared skills, and selected MCP/plugin configurations installed."
		return 0
	fi
	echo
	echo "Next steps:"
	echo "  1. Restart your terminal"
	echo "  2. Run 'claude' to start Claude Code"
	echo "     Other CLIs: 'kimi' (Kimi Code), 'agy' (Antigravity), 'cmd' (Command Code), 'grok', 'mimo', 'ctx'"
	echo "  3. Enable plugins with 'claude plugin enable <plugin-name>'"
	echo "  4. Check out the README.md for more information"
	echo

	if [ "$BACKUP" = true ]; then
		echo "Your old configs have been backed up to: $BACKUP_DIR"
	fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	main
fi
