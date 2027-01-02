#!/bin/bash

# Re-exec under bash if invoked via sh/dash. lib/require_bash.sh is POSIX-compatible
# so sh can source it and trigger the re-exec before lib/common.sh is reached.
. "$(dirname "${BASH_SOURCE:-$0}")/lib/require_bash.sh"

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/common.sh"
# Parse command-line arguments first (only when executed, not sourced).
# When sourced (e.g. from bats tests), BASH_SOURCE[0] != $0, so we skip arg
# parsing and leave DRY_RUN at whatever value the caller exported.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	DRY_RUN=false

	for arg in "$@"; do
		case $arg in
		--dry-run)
			DRY_RUN=true
			shift
			;;
		-h | --help)
			echo "Usage: $0 [--dry-run] [-h|--help]"
			exit 0
			;;
		*)
			echo "Unknown option: $arg"
			echo "Usage: $0 [--dry-run] [-h|--help]"
			exit 1
			;;
		esac
	done
fi

skill_exists_in_plugins() {
	local skill_name="$1"
	[ -d "$SCRIPT_DIR/skills/$skill_name" ]
}

copy_single() {
	local src="$1"
	local dest="$2"
	if [ -f "$src" ]; then
		execute_quoted mkdir -p "$(dirname "$dest")"
		execute_quoted cp "$src" "$dest"
		log_success "Copied: $src → $dest"
	else
		log_warning "Skipped (not found): $src"
	fi
}

# Copy a Claude subdirectory with proper logging
# Usage: copy_claude_subdirectory "source_path" "dest_path" "name_for_logging"
copy_claude_subdirectory() {
	local src="$1"
	local dest="$2"
	local name="$3"

	if [ ! -d "$src" ]; then
		return 0
	fi

	if [ -z "$(ls -A "$src" 2>/dev/null)" ]; then
		log_warning "Claude $name directory is empty"
		return 0
	fi

	execute_quoted mkdir -p "$dest"
	if execute_quoted cp -r "$src"/. "$dest"/ 2>/dev/null; then
		log_success "Copied $name directory"
	else
		log_warning "Failed to copy $name directory"
	fi
}

# Load npx-installed skill names from recommend-skills.json
# Returns skill names as a space-separated string
# Only includes entries with explicit "skill" field (specific npx-installed skills)
load_npx_skills() {
	local recommend_file="$SCRIPT_DIR/configs/recommend-skills.json"
	if [ ! -f "$recommend_file" ] || ! command -v jq &>/dev/null; then
		echo ""
		return
	fi
	# Only extract skills with explicit "skill" field (skip collections)
	jq -r '.recommended_skills[] | select(.skill) | .skill' "$recommend_file" 2>/dev/null | tr '\n' ' '
}

# Copy skills with marketplace plugin and npx-installed filtering
# Usage: copy_skills_with_filter "source_dir" "dest_dir" "tool_name"
copy_skills_with_filter() {
	local source_dir="$1"
	local dest_dir="$2"
	local tool_name="${3:-Claude Code}"

	if [ ! -d "$source_dir" ]; then
		return 0
	fi

	if [ -z "$(ls -A "$source_dir" 2>/dev/null)" ]; then
		log_warning "$tool_name skills directory is empty"
		return 0
	fi

	# Load npx-installed skills once
	local npx_skills
	npx_skills="$(load_npx_skills)"

	execute "mkdir -p '$dest_dir'"
	for skill_dir in "$source_dir"/*; do
		if [ ! -d "$skill_dir" ]; then
			continue
		fi
		local skill_name
		skill_name="$(basename "$skill_dir")"
		case "$skill_name" in
		prd | ralph | qmd-knowledge | codemap)
			# Skip marketplace plugins - managed separately
			;;
		*)
			if skill_exists_in_plugins "$skill_name"; then
				log_info "Skipping $skill_name (exists in skills)"
			elif [[ " $npx_skills " == *" $skill_name "* ]]; then
				log_info "Skipping $skill_name (npx-installed, can be reinstalled)"
			elif execute "cp -r '$skill_dir' '$dest_dir'/ 2>/dev/null"; then
				log_success "Copied skill: $skill_name"
			fi
			;;
		esac
	done
}

generate_claude_configs() {
	log_info "Generating Claude Code configs..."

	if [ ! -d "$HOME/.claude" ]; then
		log_warning "Claude Code config directory not found: $HOME/.claude"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/claude"

	# Copy core files
	copy_single "$HOME/.claude/mcp-servers.json" "$SCRIPT_DIR/configs/claude/mcp-servers.json"
	copy_single "$HOME/.claude/CLAUDE.md" "$SCRIPT_DIR/configs/claude/CLAUDE.md"

	# Copy subdirectories
	copy_claude_subdirectory "$HOME/.claude/commands" "$SCRIPT_DIR/configs/claude/commands" "commands"
	copy_claude_subdirectory "$HOME/.claude/agents" "$SCRIPT_DIR/configs/claude/agents" "agents"
	copy_claude_subdirectory "$HOME/.claude/hooks" "$SCRIPT_DIR/configs/claude/hooks" "hooks"
	copy_skills_with_filter "$HOME/.claude/skills" "$SCRIPT_DIR/configs/claude/skills" "Claude Code"

	# Copy settings.json (with Windows path fix)
	copy_claude_settings

	log_success "Claude Code configs generated"
}

copy_directory() {
	local src="$1"
	local dest="$2"
	if [ ! -d "$src" ]; then
		log_warning "Source directory not found: $src"
		return 1
	fi
	execute_quoted mkdir -p "$dest"
	if execute_quoted cp -r "$src"/. "$dest"/ 2>/dev/null; then
		log_success "Copied: $src → $dest"
	else
		log_warning "Failed to copy: $src → $dest"
	fi
}

copy_claude_settings() {
	local settings_source=""

	if [ "$IS_WINDOWS" = true ]; then
		# Windows: Claude Code uses ~/.claude directly
		settings_source="$HOME/.claude/settings.json"
	else
		# Mac/Linux: Check canonical location first
		if [ -f "$HOME/.claude/settings.json" ]; then
			settings_source="$HOME/.claude/settings.json"
		elif [ -f "$HOME/.config/claude/settings.json" ]; then
			settings_source="$HOME/.config/claude/settings.json"
			log_warning "Using XDG config path (older configuration detected)"
		else
			log_warning "settings.json not found in ~/.claude/ or ~/.config/claude/"
		fi
	fi

	if [ -n "$settings_source" ]; then
		copy_single "$settings_source" "$SCRIPT_DIR/configs/claude/settings.json"
	fi
}

generate_opencode_configs() {
	log_info "Generating OpenCode configs..."

	if [ ! -d "$HOME/.config/opencode" ]; then
		log_warning "OpenCode config directory not found: $HOME/.config/opencode"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/opencode"
	copy_single "$HOME/.config/opencode/opencode.json" "$SCRIPT_DIR/configs/opencode/opencode.json"
	copy_single "$HOME/.config/opencode/AGENTS.md" "$SCRIPT_DIR/configs/opencode/AGENTS.md"

	# Copy skills with filtering
	copy_skills_with_filter "$HOME/.config/opencode/skills" "$SCRIPT_DIR/configs/opencode/skills" "OpenCode"

	# Keep one repo layout; V2 plural definitions override matching legacy files.
	local subdir dest_subdir
	for subdir in agent agents configs; do
		dest_subdir="$subdir"
		[ "$subdir" = "agents" ] && dest_subdir="agent"
		if [ -d "$HOME/.config/opencode/$subdir" ]; then
			execute_quoted mkdir -p "$SCRIPT_DIR/configs/opencode/$dest_subdir"
			if [ -n "$(ls -A "$HOME/.config/opencode/$subdir" 2>/dev/null)" ]; then
				if execute_quoted cp -r "$HOME/.config/opencode/$subdir/". "$SCRIPT_DIR/configs/opencode/$dest_subdir/"; then
					log_success "Copied $subdir directory"
				fi
			fi
		fi
	done

	# Copy commands (skip ai/ folder which is generated from local skills)
	local item item_name
	for subdir in command commands; do
		if [ ! -d "$HOME/.config/opencode/$subdir" ]; then
			continue
		fi
		execute_quoted mkdir -p "$SCRIPT_DIR/configs/opencode/command"
		# Include hidden definitions, but never "." or ".."; an unmatched glob
		# stays literal and is skipped by the -e guard below.
		for item in "$HOME/.config/opencode/$subdir"/* "$HOME/.config/opencode/$subdir"/.[!.]* "$HOME/.config/opencode/$subdir"/..?*; do
			[ -e "$item" ] || continue
			item_name=$(basename "$item")
			if [ "$item_name" = "ai" ]; then
				log_info "Skipping ai/ command folder (generated from local skills)"
			elif execute_quoted cp -r "$item" "$SCRIPT_DIR/configs/opencode/command/"; then
				log_success "Copied command: $item_name"
			fi
		done
	done

	log_success "OpenCode configs generated"
}

generate_fx_configs() {
	log_info "Generating fx configs..."

	if [ ! -d "$HOME/.fx" ]; then
		log_warning "fx config directory not found: $HOME/.fx"
		return 0
	fi
	if [ ! -f "$HOME/.fx/AGENTS.md" ]; then
		log_warning "fx config not found: $HOME/.fx/AGENTS.md"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/fx"
	copy_single "$HOME/.fx/AGENTS.md" "$SCRIPT_DIR/configs/fx/AGENTS.md"
	log_success "fx configs generated"
}

generate_muse_configs() {
	log_info "Generating Muse Code configs..."

	if [ ! -f "$HOME/.config/muse/settings.json" ]; then
		log_warning "Muse Code config not found: $HOME/.config/muse/settings.json"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/muse"
	copy_single "$HOME/.config/muse/settings.json" "$SCRIPT_DIR/configs/muse/settings.json"
	log_success "Muse Code configs generated"
}

# The dispatcher is tracked source, not user configuration: cli.sh installs it
# from this repository, so the tracked file stays the source of truth. Exporting
# the installed copy would let a stale install revert an upstream dispatcher fix
# in the working tree. Restore the tracked file only when it is missing.
copy_amp_orb_dispatch() {
	local dest="$SCRIPT_DIR/configs/amp/orb-dispatch.sh"

	if [ -e "$dest" ]; then
		log_info "Skipped (tracked file kept): $dest"
		return 0
	fi

	copy_single "$HOME/.config/amp/orb-dispatch.sh" "$dest"
	# The provider runs this file. A home copy may not keep the executable bit.
	if [ -f "$dest" ]; then
		execute_quoted chmod +x "$dest"
	fi
}

generate_amp_configs() {
	log_info "Generating Amp configs..."

	if [ ! -d "$HOME/.config/amp" ]; then
		log_warning "Amp config directory not found: $HOME/.config/amp"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/amp"
	copy_single "$HOME/.config/amp/settings.json" "$SCRIPT_DIR/configs/amp/settings.json"

	# Copy AGENTS.md from amp config directory (preferred) or fallback to global
	if [ -f "$HOME/.config/amp/AGENTS.md" ]; then
		copy_single "$HOME/.config/amp/AGENTS.md" "$SCRIPT_DIR/configs/amp/AGENTS.md"
	elif [ -f "$HOME/.config/AGENTS.md" ]; then
		copy_single "$HOME/.config/AGENTS.md" "$SCRIPT_DIR/configs/amp/AGENTS.md"
	fi

	copy_skills_with_filter "$HOME/.config/amp/skills" "$SCRIPT_DIR/configs/amp/skills" "Amp"

	# Copy plugins
	if [ -d "$HOME/.config/amp/plugins" ]; then
		safe_copy_dir "$HOME/.config/amp/plugins" "$SCRIPT_DIR/configs/amp/plugins"
	fi

	# Migration: remove stale helper that was relocated from plugins/ to lib/.
	# If a previous install left fusion-watchdog.ts in the user's plugins dir,
	# safe_copy_dir would recreate it in the repo — remove it after copying.
	if [ -f "$SCRIPT_DIR/configs/amp/plugins/fusion-watchdog.ts" ]; then
		rm -f "$SCRIPT_DIR/configs/amp/plugins/fusion-watchdog.ts"
	fi

	# Copy shared library modules
	if [ -d "$HOME/.config/amp/lib" ]; then
		safe_copy_dir "$HOME/.config/amp/lib" "$SCRIPT_DIR/configs/amp/lib"
	fi

	# The dispatch script is installed into ~/.config/amp by cli.sh, outside
	# settings and plugins.
	copy_amp_orb_dispatch

	log_success "Amp configs generated"
}

generate_codex_configs() {
	log_info "Generating Codex CLI configs..."

	if [ ! -d "$HOME/.codex" ]; then
		log_warning "Codex CLI config directory not found: $HOME/.codex"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/codex"
	copy_single "$HOME/.codex/AGENTS.md" "$SCRIPT_DIR/configs/codex/AGENTS.md"
	copy_single "$HOME/.codex/config.json" "$SCRIPT_DIR/configs/codex/config.json"
	copy_single "$HOME/.codex/config.toml" "$SCRIPT_DIR/configs/codex/config.toml"
	copy_single "$HOME/.codex/1m.config.toml" "$SCRIPT_DIR/configs/codex/1m.config.toml"

	# Export agents
	if [ -d "$HOME/.codex/agents" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/codex/agents"
		if [ -n "$(ls -A "$HOME/.codex/agents" 2>/dev/null)" ]; then
			if execute "cp -r '$HOME/.codex/agents'/* '$SCRIPT_DIR/configs/codex/agents'/ 2>/dev/null"; then
				log_success "Codex CLI agents exported"
			fi
		fi
	fi

	log_success "Codex CLI configs generated"
}

generate_kimi_code_configs() {
	log_info "Generating Kimi Code CLI configs..."

	if [ ! -d "$HOME/.kimi-code" ]; then
		log_warning "Kimi Code CLI config directory not found: $HOME/.kimi-code"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/kimi-code"
	copy_single "$HOME/.kimi-code/AGENTS.md" "$SCRIPT_DIR/configs/kimi-code/AGENTS.md"
	copy_single "$HOME/.kimi-code/config.toml" "$SCRIPT_DIR/configs/kimi-code/config.toml"
	copy_single "$HOME/.kimi-code/mcp.json" "$SCRIPT_DIR/configs/kimi-code/mcp.json"
	copy_skills_with_filter "$HOME/.kimi-code/skills" "$SCRIPT_DIR/configs/kimi-code/skills" "Kimi Code"

	log_success "Kimi Code CLI configs generated"
}

generate_gemini_configs() {
	log_info "Generating Gemini CLI configs..."
	log_warning "⚠️  Gemini CLI is deprecated for Google One / unpaid tiers (cutoff: June 18, 2026)"
	log_warning "    Consider migrating to Antigravity CLI: https://antigravity.google/product/antigravity-cli"

	if [ ! -d "$HOME/.gemini" ]; then
		log_warning "Gemini CLI config directory not found: $HOME/.gemini"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/gemini"

	# Copy core files
	copy_single "$HOME/.gemini/AGENTS.md" "$SCRIPT_DIR/configs/gemini/AGENTS.md"
	copy_single "$HOME/.gemini/settings.json" "$SCRIPT_DIR/configs/gemini/settings.json"
	copy_single "$HOME/.gemini/GEMINI.md" "$SCRIPT_DIR/configs/gemini/GEMINI.md"

	# Copy agents directory (check both 'agents' and 'agent' for backward compat)
	for src_dir in agents agent; do
		if [ -d "$HOME/.gemini/$src_dir" ]; then
			copy_claude_subdirectory "$HOME/.gemini/$src_dir" "$SCRIPT_DIR/configs/gemini/agents" "Gemini agents"
			break
		fi
	done

	# Copy commands directory (check both 'commands' and 'command' for backward compat)
	for src_dir in commands command; do
		if [ -d "$HOME/.gemini/$src_dir" ]; then
			copy_claude_subdirectory "$HOME/.gemini/$src_dir" "$SCRIPT_DIR/configs/gemini/commands" "Gemini commands"
			break
		fi
	done

	# Copy skills from ~/.claude/skills if it exists
	if [ -d "$HOME/.claude/skills" ]; then
		copy_skills_with_filter "$HOME/.claude/skills" "$SCRIPT_DIR/configs/gemini/skills" "Gemini CLI"
	fi

	log_success "Gemini CLI configs generated"
}

generate_antigravity_configs() {
	log_info "Generating Antigravity CLI configs..."

	local antigravity_home="$HOME/.gemini/antigravity-cli"
	if [ ! -d "$antigravity_home" ]; then
		log_warning "Antigravity CLI config directory not found: $antigravity_home"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/antigravity-cli"

	copy_single "$antigravity_home/settings.json" "$SCRIPT_DIR/configs/antigravity-cli/settings.json"
	copy_single "$antigravity_home/keybindings.json" "$SCRIPT_DIR/configs/antigravity-cli/keybindings.json"
	copy_single "$antigravity_home/statusline.sh" "$SCRIPT_DIR/configs/antigravity-cli/statusline.sh"

	if [ -d "$antigravity_home/plugins" ]; then
		copy_directory "$antigravity_home/plugins" "$SCRIPT_DIR/configs/antigravity-cli/plugins"
	else
		log_warning "Antigravity plugins directory not found: $antigravity_home/plugins"
	fi

	log_success "Antigravity CLI configs generated"
}

generate_kilo_configs() {
	log_info "Generating Kilo CLI configs..."

	if [ -d "$HOME/.config/kilo" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/kilo"
		copy_single "$HOME/.config/kilo/config.json" "$SCRIPT_DIR/configs/kilo/config.json"
		log_success "Kilo CLI configs generated"
	else
		log_warning "Kilo CLI config directory not found: $HOME/.config/kilo"
	fi
}

generate_reasonix_configs() {
	log_info "Generating Reasonix configs..."
	local reasonix_dir
	reasonix_dir=$(get_reasonix_dir)

	if [ -d "$reasonix_dir" ]; then
		execute_quoted mkdir -p "$SCRIPT_DIR/configs/reasonix"
		copy_single "$reasonix_dir/config.toml" "$SCRIPT_DIR/configs/reasonix/config.toml"
		copy_single "$reasonix_dir/AGENTS.md" "$SCRIPT_DIR/configs/reasonix/AGENTS.md"
		if [ -f "$reasonix_dir/statusline.sh" ]; then
			copy_single "$reasonix_dir/statusline.sh" "$SCRIPT_DIR/configs/reasonix/statusline.sh"
		fi
		if [ -d "$reasonix_dir/hooks" ]; then
			copy_directory "$reasonix_dir/hooks" "$SCRIPT_DIR/configs/reasonix/hooks"
		fi
		if [ -d "$reasonix_dir/themes" ]; then
			copy_directory "$reasonix_dir/themes" "$SCRIPT_DIR/configs/reasonix/themes"
			log_success "Reasonix themes generated"
		fi
		log_success "Reasonix configs generated"
	else
		log_warning "Reasonix config directory not found: $reasonix_dir"
	fi
}

generate_pi_configs() {
	log_info "Generating Pi configs..."

	if [ -f "$HOME/.pi/agent/settings.json" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/pi"
		copy_single "$HOME/.pi/agent/settings.json" "$SCRIPT_DIR/configs/pi/settings.json"
		log_success "Pi configs generated"
	else
		log_warning "Pi settings.json not found: $HOME/.pi/agent/settings.json"
	fi

	if [ -d "$HOME/.pi/agent/themes" ]; then
		copy_directory "$HOME/.pi/agent/themes" "$SCRIPT_DIR/configs/pi/themes"
		log_success "Pi themes generated"
	else
		log_warning "Pi themes directory not found: $HOME/.pi/agent/themes"
	fi

	if [ -f "$HOME/.pi/agent/mcp.json" ]; then
		copy_single "$HOME/.pi/agent/mcp.json" "$SCRIPT_DIR/configs/pi/mcp.json"
	else
		log_warning "Pi MCP config not found: $HOME/.pi/agent/mcp.json"
	fi

	if [ -f "$HOME/.pi/agent/config.yml" ]; then
		copy_single "$HOME/.pi/agent/config.yml" "$SCRIPT_DIR/configs/pi/config.yml"
	fi

	if [ -f "$HOME/.pi/agent/config.yaml" ]; then
		copy_single "$HOME/.pi/agent/config.yaml" "$SCRIPT_DIR/configs/pi/config.yaml"
	fi

	if [ -f "$HOME/.pi/agent/config.json" ]; then
		copy_single "$HOME/.pi/agent/config.json" "$SCRIPT_DIR/configs/pi/config.json"
	fi

	# Export agents
	if [ -d "$HOME/.pi/agent/agents" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/pi/agents"
		if [ -n "$(ls -A "$HOME/.pi/agent/agents" 2>/dev/null)" ]; then
			if execute "cp -r '$HOME/.pi/agent/agents'/* '$SCRIPT_DIR/configs/pi/agents'/ 2>/dev/null"; then
				log_success "Pi agents exported"
			fi
		fi
	fi
}
generate_pi_roam_configs() {
	local roam_dir="$HOME/.config/pi"
	if [ ! -d "$roam_dir" ]; then
		log_info "Pi Roam config directory not found: $roam_dir - skipping"
		return 0
	fi

	log_info "Generating Pi Roam configs..."

	# AGENTS.md and mcp.json have one source, configs/pi/, shared with Pi.
	# Exporting Roam's copy would overwrite newer Pi edits with an older file,
	# so report drift instead.
	local name
	for name in AGENTS.md mcp.json; do
		if [ -f "$roam_dir/$name" ] && ! cmp -s "$roam_dir/$name" "$SCRIPT_DIR/configs/pi/$name"; then
			log_warning "$roam_dir/$name differs from configs/pi/$name; edit Pi's copy, then rerun cli.sh --with-tools=pi-roam"
		fi
	done

	# Installed plugins and server/<name>/ are live per-machine state; only
	# prompts are portable. Reinstall plugins with: pi-roam plugin install <source>
	# Roam reads only direct *.md prompts; this skips the installer's .bak files.
	local prompt
	for prompt in "$roam_dir/prompts"/*.md; do
		[ -f "$prompt" ] || continue
		copy_single "$prompt" "$SCRIPT_DIR/configs/pi-roam/prompts/$(basename "$prompt")"
	done
	log_success "Pi Roam configs generated"
}

generate_zaly_configs() {
	log_info "Generating Zaly configs..."

	local zaly_config="$HOME/.config/zaly/config.json"
	# Export only the MCP servers; the rest holds machine-local trust and resource choices.
	local exported formatted biome
	if [ ! -f "$zaly_config" ]; then
		log_warning "Zaly config.json not found: $zaly_config"
	# Slurp and require one object: jq otherwise accepts empty input or several values silently.
	elif ! exported=$(jq -e -s --tab 'select(length == 1 and (.[0] | type) == "object") | .[0] | {"$schema": "https://zaly.dev/schemas/config.schema.json", mcp: (.mcp // {})}' "$zaly_config"); then
		log_warning "Zaly config.json is not one JSON object; kept configs/zaly/config.json: $zaly_config"
	elif [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] Would export MCP servers from $zaly_config to configs/zaly/config.json"
	else
		# jq expands short arrays onto many lines, which biome ci rejects.
		biome="$SCRIPT_DIR/node_modules/.bin/biome"
		[ -x "$biome" ] || biome=$(command -v biome || true)
		if [ -n "$biome" ] && formatted=$(cd "$SCRIPT_DIR" && printf '%s\n' "$exported" |
			"$biome" format --stdin-file-path=configs/zaly/config.json 2>/dev/null); then
			exported="$formatted"
		else
			log_warning "Could not format with Biome; run 'biome check --write configs/zaly/config.json' after export"
		fi
		mkdir -p "$SCRIPT_DIR/configs/zaly"
		printf '%s\n' "$exported" >"$SCRIPT_DIR/configs/zaly/config.json"
		log_success "Zaly MCP servers exported"
	fi

	if [ -d "$HOME/.config/zaly/commands" ]; then
		copy_directory "$HOME/.config/zaly/commands" "$SCRIPT_DIR/configs/zaly/commands"
	fi
}

generate_omp_configs() {
	log_info "Generating Oh My Pi (omp) configs..."

	if [ ! -d "$HOME/.omp" ]; then
		log_warning "Oh My Pi (omp) config directory not found: $HOME/.omp"
		return 0
	fi

	local omp_exported=false
	execute_quoted mkdir -p "$SCRIPT_DIR/configs/omp"

	if [ -f "$HOME/.omp/agent/config.yml" ]; then
		copy_single "$HOME/.omp/agent/config.yml" "$SCRIPT_DIR/configs/omp/config.yml" && omp_exported=true
	elif [ -f "$HOME/.omp/config.yml" ]; then
		copy_single "$HOME/.omp/config.yml" "$SCRIPT_DIR/configs/omp/config.yml" && omp_exported=true
	elif [ -f "$HOME/.omp/agent/config.yaml" ]; then
		copy_single "$HOME/.omp/agent/config.yaml" "$SCRIPT_DIR/configs/omp/config.yaml" && omp_exported=true
	elif [ -f "$HOME/.omp/config.yaml" ]; then
		copy_single "$HOME/.omp/config.yaml" "$SCRIPT_DIR/configs/omp/config.yaml" && omp_exported=true
	elif [ -f "$HOME/.omp/agent/config.json" ]; then
		copy_single "$HOME/.omp/agent/config.json" "$SCRIPT_DIR/configs/omp/config.json" && omp_exported=true
	elif [ -f "$HOME/.omp/config.json" ]; then
		copy_single "$HOME/.omp/config.json" "$SCRIPT_DIR/configs/omp/config.json" && omp_exported=true
	fi

	if [ -f "$HOME/.omp/agent/AGENTS.md" ]; then
		copy_single "$HOME/.omp/agent/AGENTS.md" "$SCRIPT_DIR/configs/omp/AGENTS.md" && omp_exported=true
	elif [ -f "$HOME/.omp/AGENTS.md" ]; then
		copy_single "$HOME/.omp/AGENTS.md" "$SCRIPT_DIR/configs/omp/AGENTS.md" && omp_exported=true
	fi

	if [ -f "$HOME/.omp/agent/models.json" ]; then
		copy_single "$HOME/.omp/agent/models.json" "$SCRIPT_DIR/configs/omp/models.json" && omp_exported=true
	elif [ -f "$HOME/.omp/models.json" ]; then
		copy_single "$HOME/.omp/models.json" "$SCRIPT_DIR/configs/omp/models.json" && omp_exported=true
	fi

	if [ -d "$HOME/.omp/agent/themes" ]; then
		copy_directory "$HOME/.omp/agent/themes" "$SCRIPT_DIR/configs/omp/themes" && omp_exported=true
		log_success "Oh My Pi (omp) themes generated"
	elif [ -d "$HOME/.omp/themes" ]; then
		copy_directory "$HOME/.omp/themes" "$SCRIPT_DIR/configs/omp/themes" && omp_exported=true
		log_success "Oh My Pi (omp) themes generated"
	else
		log_warning "Oh My Pi (omp) themes directory not found: $HOME/.omp/agent/themes"
	fi

	if [ -f "$HOME/.omp/agent/mcp.json" ]; then
		copy_single "$HOME/.omp/agent/mcp.json" "$SCRIPT_DIR/configs/omp/mcp.json" && omp_exported=true
	elif [ -f "$HOME/.omp/mcp.json" ]; then
		copy_single "$HOME/.omp/mcp.json" "$SCRIPT_DIR/configs/omp/mcp.json" && omp_exported=true
	else
		log_warning "Oh My Pi (omp) MCP config not found: $HOME/.omp/agent/mcp.json"
	fi

	for src_dir in "$HOME/.omp/agent/agents" "$HOME/.omp/agents"; do
		if [ -d "$src_dir" ] && [ -n "$(ls -A "$src_dir" 2>/dev/null)" ]; then
			execute_quoted mkdir -p "$SCRIPT_DIR/configs/omp/agents"
			if copy_directory "$src_dir" "$SCRIPT_DIR/configs/omp/agents"; then
				log_success "Oh My Pi (omp) agents exported"
				omp_exported=true
			fi
			break
		fi
	done

	if [ "$omp_exported" = true ]; then
		log_success "Oh My Pi (omp) configs generated"
	else
		log_warning "No Oh My Pi (omp) configs found to export"
	fi
}

generate_commandcode_configs() {
	log_info "Generating Command Code configs..."

	if [ ! -d "$HOME/.commandcode" ]; then
		log_warning "Command Code config directory not found: $HOME/.commandcode"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/commandcode"

	if [ -f "$HOME/.commandcode/settings.json" ]; then
		copy_single "$HOME/.commandcode/settings.json" "$SCRIPT_DIR/configs/commandcode/settings.json"
		log_success "Command Code settings.json generated"
	else
		log_warning "Command Code settings.json not found: $HOME/.commandcode/settings.json"
	fi

	if [ -f "$HOME/.commandcode/AGENTS.md" ]; then
		copy_single "$HOME/.commandcode/AGENTS.md" "$SCRIPT_DIR/configs/commandcode/AGENTS.md"
		log_success "Command Code AGENTS.md generated"
	else
		log_warning "Command Code AGENTS.md not found: $HOME/.commandcode/AGENTS.md"
	fi

	if [ -d "$HOME/.commandcode/agents" ]; then
		copy_directory "$HOME/.commandcode/agents" "$SCRIPT_DIR/configs/commandcode/agents"
		log_success "Command Code agents generated"
	else
		log_warning "Command Code agents directory not found: $HOME/.commandcode/agents"
	fi

	if [ -d "$HOME/.commandcode/commands" ]; then
		copy_directory "$HOME/.commandcode/commands" "$SCRIPT_DIR/configs/commandcode/commands"
		log_success "Command Code commands generated"
	else
		log_warning "Command Code commands directory not found: $HOME/.commandcode/commands"
	fi

	if [ -d "$HOME/.commandcode/skills" ]; then
		copy_skills_with_filter "$HOME/.commandcode/skills" "$SCRIPT_DIR/configs/commandcode/skills" "Command Code"
		log_success "Command Code skills generated"
	else
		log_warning "Command Code skills directory not found: $HOME/.commandcode/skills"
	fi

	if [ -d "$HOME/.commandcode/hooks" ]; then
		copy_directory "$HOME/.commandcode/hooks" "$SCRIPT_DIR/configs/commandcode/hooks"
		log_success "Command Code hooks generated"
	else
		log_warning "Command Code hooks directory not found: $HOME/.commandcode/hooks"
	fi

	if [ -f "$HOME/.commandcode/mcp.json" ]; then
		copy_single "$HOME/.commandcode/mcp.json" "$SCRIPT_DIR/configs/commandcode/mcp.json"
		log_success "Command Code mcp.json generated"
	else
		log_warning "Command Code mcp.json not found: $HOME/.commandcode/mcp.json"
	fi

	log_success "Command Code configs generated"
}

generate_copilot_configs() {
	log_info "Generating GitHub Copilot CLI configs..."

	if [ ! -f "$HOME/.copilot/copilot-instructions.md" ] && [ ! -f "$HOME/.copilot/mcp-config.json" ]; then
		log_warning "GitHub Copilot CLI configs not found in: $HOME/.copilot"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/copilot\""

	if [ -f "$HOME/.copilot/copilot-instructions.md" ]; then
		copy_single "$HOME/.copilot/copilot-instructions.md" "$SCRIPT_DIR/configs/copilot/AGENTS.md"
	else
		log_warning "GitHub Copilot CLI instructions not found: $HOME/.copilot/copilot-instructions.md"
	fi

	if [ -f "$HOME/.copilot/mcp-config.json" ]; then
		copy_single "$HOME/.copilot/mcp-config.json" "$SCRIPT_DIR/configs/copilot/mcp-config.json"
	else
		log_warning "GitHub Copilot MCP config not found: $HOME/.copilot/mcp-config.json"
	fi

	# Export agents
	if [ -d "$HOME/.copilot/agents" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/copilot/agents"
		if [ -n "$(ls -A "$HOME/.copilot/agents" 2>/dev/null)" ]; then
			if execute "cp -r '$HOME/.copilot/agents'/* '$SCRIPT_DIR/configs/copilot/agents'/ 2>/dev/null"; then
				log_success "GitHub Copilot agents exported"
			fi
		fi
	fi

	log_success "GitHub Copilot CLI configs generated"
}

generate_cursor_configs() {
	log_info "Generating Cursor Agent CLI configs..."

	if [ -f "$HOME/.cursor/rules/general.mdc" ]; then
		execute "mkdir -p \"$SCRIPT_DIR/configs/cursor\""
		copy_single "$HOME/.cursor/rules/general.mdc" "$SCRIPT_DIR/configs/cursor/AGENTS.md"
		log_success "Cursor Agent CLI configs generated"
	else
		log_warning "Cursor Agent CLI rules not found: $HOME/.cursor/rules/general.mdc"
	fi

	if [ -f "$HOME/.cursor/mcp.json" ]; then
		execute "mkdir -p \"$SCRIPT_DIR/configs/cursor\""
		copy_single "$HOME/.cursor/mcp.json" "$SCRIPT_DIR/configs/cursor/mcp.json"
		log_success "Cursor MCP config generated"
	else
		log_warning "Cursor MCP config not found: $HOME/.cursor/mcp.json"
	fi

	if [ -d "$HOME/.cursor/skills" ]; then
		copy_skills_with_filter "$HOME/.cursor/skills" "$SCRIPT_DIR/configs/cursor/skills" "Cursor"
		log_success "Cursor skills generated"
	else
		log_warning "Cursor skills directory not found: $HOME/.cursor/skills"
	fi

	if [ -d "$HOME/.cursor/agents" ]; then
		copy_claude_subdirectory "$HOME/.cursor/agents" "$SCRIPT_DIR/configs/cursor/agents" "Cursor agents"
	else
		log_warning "Cursor agents directory not found: $HOME/.cursor/agents"
	fi

	if [ -d "$HOME/.cursor/commands" ]; then
		copy_claude_subdirectory "$HOME/.cursor/commands" "$SCRIPT_DIR/configs/cursor/commands" "Cursor commands"
	else
		log_warning "Cursor commands directory not found: $HOME/.cursor/commands"
	fi
}

generate_conductor_configs() {
	log_info "Generating Conductor configs..."

	if [ ! -d "$HOME/.conductor" ] && [ ! -d "/Applications/Conductor.app" ]; then
		log_warning "Conductor not found"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/conductor\""

	if [ -f "$HOME/.conductor/settings.toml" ]; then
		copy_single "$HOME/.conductor/settings.toml" "$SCRIPT_DIR/configs/conductor/settings.toml"
		log_success "Conductor settings generated"
	else
		log_warning "Conductor settings not found: $HOME/.conductor/settings.toml"
	fi

	if [ -f "$HOME/.conductor/AGENTS.md" ]; then
		copy_single "$HOME/.conductor/AGENTS.md" "$SCRIPT_DIR/configs/conductor/AGENTS.md"
		log_success "Conductor AGENTS.md generated"
	else
		log_warning "Conductor AGENTS.md not found: $HOME/.conductor/AGENTS.md"
	fi
}

generate_factory_configs() {
	log_info "Generating Factory Droid configs..."

	if [ ! -d "$HOME/.factory" ] && ! command -v droid &>/dev/null; then
		log_warning "Factory Droid not found (install with: npm install -g @factory/cli)"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/factory\""

	if [ -f "$HOME/.factory/AGENTS.md" ]; then
		copy_single "$HOME/.factory/AGENTS.md" "$SCRIPT_DIR/configs/factory/AGENTS.md"
	else
		log_warning "Factory Droid AGENTS.md not found: $HOME/.factory/AGENTS.md"
	fi

	if [ -d "$HOME/.factory/droids" ] && find "$HOME/.factory/droids" -maxdepth 1 -type f -name '*.md' | grep -q .; then
		execute "mkdir -p \"$SCRIPT_DIR/configs/factory/droids\""
		for droid_file in "$HOME/.factory/droids"/*.md; do
			if [ -f "$droid_file" ]; then
				local droid_name
				droid_name="$(basename "$droid_file")"
				copy_single "$droid_file" "$SCRIPT_DIR/configs/factory/droids/$droid_name"
			fi
		done
	else
		log_warning "Factory Droid droids directory not found or empty: $HOME/.factory/droids"
	fi

	# Export mcp.json and settings.json
	[ -f "$HOME/.factory/mcp.json" ] && copy_single "$HOME/.factory/mcp.json" "$SCRIPT_DIR/configs/factory/mcp.json"
	[ -f "$HOME/.factory/settings.json" ] && copy_single "$HOME/.factory/settings.json" "$SCRIPT_DIR/configs/factory/settings.json"

	log_success "Factory Droid configs generated"
}

generate_orca_configs() {
	log_info "Generating Orca configs..."

	local orca_home="$HOME/Library/Application Support/orca"
	local hooks_dir="$orca_home/agent-hooks"

	if [ ! -d "$hooks_dir" ]; then
		log_warning "Orca agent hooks directory not found: $hooks_dir"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/orca/agent-hooks"
	for hook_file in "$hooks_dir"/*.sh; do
		if [ -f "$hook_file" ]; then
			local hook_name
			hook_name="$(basename "$hook_file")"
			copy_single "$hook_file" "$SCRIPT_DIR/configs/orca/agent-hooks/$hook_name"
		fi
	done

	log_success "Orca configs generated"
}

generate_grok_configs() {
	log_info "Generating Grok CLI configs..."

	if [ ! -d "$HOME/.grok" ]; then
		log_warning "Grok CLI config directory not found: $HOME/.grok"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/grok"

	copy_single "$HOME/.grok/AGENTS.md" "$SCRIPT_DIR/configs/grok/AGENTS.md"
	copy_single "$HOME/.grok/config.toml" "$SCRIPT_DIR/configs/grok/config.toml"

	if [ -d "$HOME/.grok/themes" ]; then
		copy_directory "$HOME/.grok/themes" "$SCRIPT_DIR/configs/grok/themes"
		log_success "Grok themes generated"
	fi

	# Export optional subdirectories (skills/, plugins/, hooks/)
	[ -d "$HOME/.grok/skills" ] && copy_directory "$HOME/.grok/skills" "$SCRIPT_DIR/configs/grok/skills"
	[ -d "$HOME/.grok/plugins" ] && copy_directory "$HOME/.grok/plugins" "$SCRIPT_DIR/configs/grok/plugins"
	[ -d "$HOME/.grok/hooks" ] && copy_directory "$HOME/.grok/hooks" "$SCRIPT_DIR/configs/grok/hooks"

	log_success "Grok CLI configs generated"
}

generate_mimo_configs() {
	log_info "Generating MiMo-Code configs..."

	if [ ! -d "$HOME/.config/mimocode" ]; then
		log_warning "MiMo-Code config directory not found: $HOME/.config/mimocode"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/mimo"

	copy_single "$HOME/.config/mimocode/AGENTS.md" "$SCRIPT_DIR/configs/mimo/AGENTS.md"
	copy_single "$HOME/.config/mimocode/mimocode.jsonc" "$SCRIPT_DIR/configs/mimo/mimocode.jsonc"
	copy_single "$HOME/.config/mimocode/tui.json" "$SCRIPT_DIR/configs/mimo/tui.json"

	if [ -d "$HOME/.config/mimocode/themes" ]; then
		copy_directory "$HOME/.config/mimocode/themes" "$SCRIPT_DIR/configs/mimo/themes"
		log_success "MiMo-Code themes generated"
	fi

	if [ -d "$HOME/.config/mimocode/agent" ]; then
		copy_directory "$HOME/.config/mimocode/agent" "$SCRIPT_DIR/configs/mimo/agent"
		log_success "MiMo-Code agents generated"
	fi

	if [ -d "$HOME/.config/mimocode/command" ]; then
		copy_directory "$HOME/.config/mimocode/command" "$SCRIPT_DIR/configs/mimo/command"
		log_success "MiMo-Code commands generated"
	fi

	# Export optional subdirectories
	[ -d "$HOME/.config/mimocode/plugins" ] && copy_directory "$HOME/.config/mimocode/plugins" "$SCRIPT_DIR/configs/mimo/plugins"
	[ -d "$HOME/.config/mimocode/skills" ] && copy_directory "$HOME/.config/mimocode/skills" "$SCRIPT_DIR/configs/mimo/skills"

	log_success "MiMo-Code configs generated"
}

generate_ctx_configs() {
	log_info "Generating ctx configs..."

	if [ ! -d "$HOME/.ctx" ]; then
		log_warning "ctx config directory not found: $HOME/.ctx"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/ctx\""

	copy_single "$HOME/.ctx/config.toml" "$SCRIPT_DIR/configs/ctx/config.toml"

	log_success "ctx configs generated"
}

generate_hunk_configs() {
	log_info "Generating Hunk configs..."
	local hunk_dir="${XDG_CONFIG_HOME:-$HOME/.config}/hunk"

	if [ ! -d "$hunk_dir" ]; then
		log_warning "Hunk config directory not found: $hunk_dir"
		return 0
	fi

	if [ ! -f "$hunk_dir/config.toml" ]; then
		log_warning "Hunk config not found: $hunk_dir/config.toml"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/hunk\""

	copy_single "$hunk_dir/config.toml" "$SCRIPT_DIR/configs/hunk/config.toml"

	log_success "Hunk configs generated"
}

generate_qodercli_configs() {
	log_info "Generating Qoder CLI configs..."

	if [ ! -d "$HOME/.qoder" ]; then
		log_warning "Qoder CLI config directory not found: $HOME/.qoder"
		return 0
	fi

	execute "mkdir -p $SCRIPT_DIR/configs/qodercli"

	copy_single "$HOME/.qoder/AGENTS.md" "$SCRIPT_DIR/configs/qodercli/AGENTS.md"

	copy_single "$HOME/.qoder/settings.json" "$SCRIPT_DIR/configs/qodercli/settings.json"

	log_success "Qoder CLI configs generated"
}

generate_deepseek_harness_configs() {
	log_info "Generating DeepSeek Harness configs..."
	local dsh_home="${DSH_HOME:-$HOME/.dsh}"

	if [ ! -d "$dsh_home" ]; then
		log_warning "DeepSeek Harness config directory not found: $dsh_home"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/deepseek-harness"

	copy_single "$dsh_home/AGENTS.md" "$SCRIPT_DIR/configs/deepseek-harness/AGENTS.md"
	copy_single "$dsh_home/settings.yaml" "$SCRIPT_DIR/configs/deepseek-harness/settings.yaml"
	copy_single "$dsh_home/cordis.patch.yml" "$SCRIPT_DIR/configs/deepseek-harness/cordis.patch.yml"

	log_success "DeepSeek Harness configs generated"
}

generate_kiro_configs() {
	log_info "Generating Kiro CLI configs..."

	if [ ! -d "$HOME/.kiro" ]; then
		log_warning "Kiro CLI config directory not found: $HOME/.kiro"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/kiro\""

	copy_single "$HOME/.kiro/AGENTS.md" "$SCRIPT_DIR/configs/kiro/AGENTS.md"
	copy_single "$HOME/.kiro/settings.json" "$SCRIPT_DIR/configs/kiro/settings.json"
	copy_single "$HOME/.kiro/settings/mcp.json" "$SCRIPT_DIR/configs/kiro/mcp.json"
	copy_single "$HOME/.kiro/settings/cli.json" "$SCRIPT_DIR/configs/kiro/cli.json"

	# Export agents (JSON configs)
	if [ -d "$HOME/.kiro/agents" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/kiro/agents"
		for agent_file in "$HOME/.kiro/agents"/*.json; do
			[ -f "$agent_file" ] || continue
			copy_single "$agent_file" "$SCRIPT_DIR/configs/kiro/agents/$(basename "$agent_file")"
		done
		log_success "Kiro agent configs exported"
	fi

	# Export shared prompts
	if [ -d "$HOME/.kiro/shared" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/kiro/shared"
		if [ -n "$(ls -A "$HOME/.kiro/shared" 2>/dev/null)" ]; then
			if execute "cp -r '$HOME/.kiro/shared'/* '$SCRIPT_DIR/configs/kiro/shared'/ 2>/dev/null"; then
				log_success "Kiro shared prompts exported"
			fi
		fi
	fi

	log_success "Kiro CLI configs generated"
}

generate_delta_configs() {
	log_info "Generating Delta configs..."

	local delta_settings_dir
	delta_settings_dir=$(get_delta_settings_dir)
	local delta_settings_file="$delta_settings_dir/settings.json"
	local delta_rules_file="$HOME/.config/delta/AGENTS.md"
	if [ ! -f "$delta_settings_file" ] || [ ! -f "$delta_rules_file" ]; then
		log_warning "Delta managed config files not found"
		[ -f "$delta_settings_file" ] || log_warning "Missing: $delta_settings_file"
		[ -f "$delta_rules_file" ] || log_warning "Missing: $delta_rules_file"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/delta\""
	copy_single "$delta_settings_file" "$SCRIPT_DIR/configs/delta/settings.json"
	copy_single "$delta_rules_file" "$SCRIPT_DIR/configs/delta/AGENTS.md"

	log_success "Delta configs generated"
}

generate_openmausbot_configs() {
	# Strict opt-in: the OpenMausBot data directory is live application state
	# (credentials, transcripts, databases). Only an explicit
	# OPENMAUSBOT_EXPORT=1 copies the registry files. See
	# configs/openmausbot/README.md for what is included and excluded, and the
	# app's encrypted full backup for recovery.
	if [ "${OPENMAUSBOT_EXPORT:-0}" != "1" ]; then
		log_info "Skipping OpenMausBot export (opt-in; set OPENMAUSBOT_EXPORT=1)"
		return 0
	fi

	log_info "Generating OpenMausBot configs..."

	local omb_dir dest file
	omb_dir="${OMB_DATA_DIR:-$HOME/.openmausbot}"
	dest="$SCRIPT_DIR/configs/openmausbot"

	if [ ! -d "$omb_dir" ]; then
		log_warning "OpenMausBot data directory not found: $omb_dir"
		return 0
	fi

	# The export prunes files under $dest, so a data directory inside it
	# (directly or through a symlink) would lose live app state.
	local omb_real dest_real
	omb_real=$(cd "$omb_dir" && pwd -P)
	if [ -d "$dest" ]; then
		dest_real=$(cd "$dest" && pwd -P)
	else
		dest_real="$(cd "$SCRIPT_DIR" && pwd -P)/configs/openmausbot"
	fi
	case "$omb_real/" in
	"$dest_real/"*)
		log_error "OMB_DATA_DIR must not be inside $dest - skipping OpenMausBot export"
		return 0
		;;
	esac

	execute_quoted mkdir -p "$dest"

	# bots.json carries the roster, the personas, and each bot's project
	# paths; default-bot.json maps account emails to default bots. Both are personal
	# data, so the exported snapshot stays local (gitignored) and is never
	# committed.
	for file in bots.json default-bot.json; do
		if [ -f "$omb_dir/$file" ]; then
			copy_single "$omb_dir/$file" "$dest/$file"
		else
			# Prune a snapshot the app no longer has instead of leaving the
			# previous export in place.
			execute_quoted rm -f "$dest/$file"
			log_warning "Skipped (not found): $omb_dir/$file"
		fi
	done

	# Per-bot SOUL.md mirrors are derived state the app regenerates on every
	# save, so they are not exported. Remove any left by an earlier export.
	if [ -d "$dest/bots" ]; then
		execute_quoted rm -rf "$dest/bots"
	fi

	log_warning "The exported roster holds personas, project paths, and account emails"
	log_warning "It is gitignored and must never be committed to this public repository"
	log_warning "Transcripts, attachments, credentials, and databases are not exported"
	log_warning "Full recovery: Settings → Import & export → Export full backup (encrypted .ombbackup)"
	log_success "OpenMausBot configs generated"
}

generate_omniroute_configs() {
	# Strict opt-in: the OmniRoute database holds every provider connection
	# (OAuth tokens and API keys, encrypted at rest) and exports only together
	# with the STORAGE_ENCRYPTION_KEY in ~/.omniroute/.env. Only an explicit
	# OMNIROUTE_EXPORT=1 creates a backup. See configs/omniroute/README.md for
	# what is included and excluded, and the spike findings recorded there
	# (the JSON config-sync bundle cannot be imported by the CLI in 3.8.55).
	if [ "${OMNIROUTE_EXPORT:-0}" != "1" ]; then
		log_info "Skipping OmniRoute export (opt-in; set OMNIROUTE_EXPORT=1)"
		return 0
	fi

	log_info "Generating OmniRoute configs..."

	local omni_dir dest backup_name backup_dir
	omni_dir="${OMNIROUTE_DATA_DIR:-$HOME/.omniroute}"
	dest="$SCRIPT_DIR/configs/omniroute"
	backup_name="my-ai-tools-export"
	backup_dir="$omni_dir/backups/omniroute-backup-$backup_name"

	if ! command -v omniroute >/dev/null 2>&1; then
		log_error "OmniRoute CLI not found on PATH - cannot create a backup. Skipping OmniRoute export"
		return 0
	fi

	if [ ! -d "$omni_dir" ]; then
		log_warning "OmniRoute data directory not found: $omni_dir"
		return 0
	fi

	# The export copies files under $dest, so a data directory inside it
	# (directly or through a symlink) would lose live app state.
	local omni_real dest_real
	omni_real=$(cd "$omni_dir" && pwd -P)
	if [ -d "$dest" ]; then
		dest_real=$(cd "$dest" && pwd -P)
	else
		dest_real="$(cd "$SCRIPT_DIR" && pwd -P)/configs/omniroute"
	fi
	case "$omni_real/" in
	"$dest_real/"*)
		log_error "OMNIROUTE_DATA_DIR must not be inside $dest - skipping OmniRoute export"
		return 0
		;;
	esac

	# A consistent snapshot comes from OmniRoute itself, never from copying
	# the live storage.sqlite (WAL) by hand.
	if ! execute_quoted omniroute backup create --name "$backup_name"; then
		log_error "omniroute backup create failed - skipping OmniRoute export"
		return 0
	fi

	if [ "$DRY_RUN" = true ]; then
		execute_quoted mkdir -p "$dest"
		execute_quoted cp "$backup_dir/storage.sqlite" "$dest/storage.sqlite"
		execute_quoted cp "$omni_dir/.env" "$dest/.env"
		log_success "OmniRoute configs generated"
		return 0
	fi

	if [ ! -f "$backup_dir/storage.sqlite" ]; then
		log_error "Backup database not found: $backup_dir/storage.sqlite - skipping OmniRoute export"
		return 0
	fi

	execute_quoted mkdir -p "$dest"
	copy_single "$backup_dir/storage.sqlite" "$dest/storage.sqlite"
	if [ -f "$backup_dir/backup-info.json" ]; then
		copy_single "$backup_dir/backup-info.json" "$dest/backup-info.json"
	fi

	# Provider credentials are encrypted at rest with the key in .env, so the
	# database is only usable on another machine together with that file.
	# Prune a stale key when the source no longer has one: a mismatched key
	# would silently make the restored credentials undecryptable.
	if [ -f "$omni_dir/.env" ]; then
		copy_single "$omni_dir/.env" "$dest/.env"
		execute_quoted chmod 600 "$dest/.env"
	else
		execute_quoted rm -f "$dest/.env"
		log_warning "No $omni_dir/.env found - restored provider credentials will not decrypt without the matching STORAGE_ENCRYPTION_KEY"
	fi
	execute_quoted chmod 600 "$dest/storage.sqlite"

	log_warning "The exported database holds provider credentials (OAuth tokens and API keys)"
	log_warning "It is gitignored and must never be committed to this public repository"
	log_warning "Move storage.sqlite and .env to the new machine over a trusted channel only"
	log_warning "Call logs, usage history, tunnels, and db_backups are not exported"
	log_success "OmniRoute configs generated"
}


generate_codiff_configs() {
	log_info "Generating Codiff configs..."

	if [ ! -d "$HOME/.codiff" ]; then
		log_warning "Codiff config directory not found: $HOME/.codiff"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/codiff\""

	copy_single "$HOME/.codiff/codiff.jsonc" "$SCRIPT_DIR/configs/codiff/codiff.jsonc"

	log_success "Codiff configs generated"
}

generate_devin_configs() {
	log_info "Generating Devin CLI configs..."

	if [ ! -d "$HOME/.config/devin" ]; then
		log_warning "Devin CLI config directory not found: $HOME/.config/devin"
		return 0
	fi

	execute "mkdir -p \"$SCRIPT_DIR/configs/devin\""

	copy_single "$HOME/.config/devin/AGENTS.md" "$SCRIPT_DIR/configs/devin/AGENTS.md"
	copy_single "$HOME/.config/devin/config.json" "$SCRIPT_DIR/configs/devin/config.json"

	log_success "Devin CLI configs generated"
}

generate_cline_configs() {
	log_info "Generating Cline configs..."

	if [ ! -d "$HOME/.cline" ]; then
		log_warning "Cline config directory not found: $HOME/.cline"
		return 0
	fi

	execute_quoted mkdir -p "$SCRIPT_DIR/configs/cline"

	# Copy settings files
	copy_single "$HOME/.cline/data/settings/cline_mcp_settings.json" "$SCRIPT_DIR/configs/cline/mcp-settings.json"
	copy_single "$HOME/.cline/data/settings/models.json" "$SCRIPT_DIR/configs/cline/models.json"
	copy_single "$HOME/.cline/data/settings/providers.json" "$SCRIPT_DIR/configs/cline/providers.json"

	# Copy kanban config
	copy_single "$HOME/.cline/kanban/config.json" "$SCRIPT_DIR/configs/cline/kanban-config.json"

	# Export skills
	if [ -d "$HOME/.cline/skills" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/cline/skills"
		if [ -n "$(ls -A "$HOME/.cline/skills" 2>/dev/null)" ]; then
			if execute "cp -r '$HOME/.cline/skills'/* '$SCRIPT_DIR/configs/cline/skills'/ 2>/dev/null"; then
				log_success "Cline skills exported"
			fi
		fi
	fi

	# Copy global rules back to repo
	# Prefer ~/.agents/AGENTS.md (canonical cross-tool source); fall back to ~/.cline/rules/01-guidelines.md
	if [ -f "$HOME/.agents/AGENTS.md" ]; then
		copy_single "$HOME/.agents/AGENTS.md" "$SCRIPT_DIR/configs/cline/AGENTS.md"
	elif [ -f "$HOME/.cline/rules/01-guidelines.md" ]; then
		copy_single "$HOME/.cline/rules/01-guidelines.md" "$SCRIPT_DIR/configs/cline/AGENTS.md"
	fi

	# Copy Cline-specific skills back to repo
	copy_skills_with_filter "$HOME/.cline/skills" "$SCRIPT_DIR/configs/cline/skills" "Cline"

	# Copy hooks back to repo
	if [ -d "$HOME/.cline/hooks" ]; then
		execute_quoted mkdir -p "$SCRIPT_DIR/configs/cline/hooks"
		execute_quoted rm -rf "$SCRIPT_DIR/configs/cline/hooks"
		safe_copy_dir "$HOME/.cline/hooks" "$SCRIPT_DIR/configs/cline/hooks"
	fi

	log_success "Cline configs generated"
}

generate_best_practices() {
	log_info "Generating best-practices.md..."
	copy_single "$HOME/.ai-tools/best-practices.md" "$SCRIPT_DIR/configs/best-practices.md"
	copy_single "$HOME/.ai-tools/agent-memory.md" "$SCRIPT_DIR/configs/agent-memory-guidelines.md"
	copy_single "$HOME/.ai-tools/fable-guide.md" "$SCRIPT_DIR/configs/fable-guide.md"

	if [ -f "$HOME/.ai-tools/implementation-notes.md" ]; then
		copy_single "$HOME/.ai-tools/implementation-notes.md" "$SCRIPT_DIR/configs/implementation-notes-guidelines.md"
	fi
}

generate_memory_md() {
	log_info "Generating MEMORY.md..."

	if [ -f "$HOME/.ai-tools/MEMORY.md" ]; then
		copy_single "$HOME/.ai-tools/MEMORY.md" "$SCRIPT_DIR/MEMORY.md"
	elif [ -f "$SCRIPT_DIR/MEMORY.md" ]; then
		log_success "MEMORY.md already exists in repository (skipping)"
	else
		log_warning "MEMORY.md not found in ~/.ai-tools/ or repository root"
	fi
}

generate_ai_launcher_configs() {
	log_info "Generating ai-launcher configs..."

	if [ -f "$HOME/.config/ai-launcher/config.json" ]; then
		execute "mkdir -p $SCRIPT_DIR/configs/ai-launcher"
		copy_single "$HOME/.config/ai-launcher/config.json" "$SCRIPT_DIR/configs/ai-launcher/config.json"
		log_success "ai-launcher configs generated"
	else
		log_warning "ai-launcher config not found: $HOME/.config/ai-launcher/config.json"
	fi
}

sanitize_absolute_paths() {
	if [ "$DRY_RUN" = true ]; then
		return 0
	fi

	log_info "Sanitizing absolute paths in exported configs..."
	local target_dir="$SCRIPT_DIR/configs"
	if [ ! -d "$target_dir" ]; then
		return 0
	fi

	node -e '
		const fs = require("fs");
		const path = require("path");
		const home = process.env.HOME;
		if (!home) process.exit(0);

		function walk(dir) {
			if (fs.lstatSync(dir).isSymbolicLink()) return;
			const files = fs.readdirSync(dir);
			for (const file of files) {
				const fullPath = path.join(dir, file);
				// lstat: a symlink is neither a directory nor a file here, so the
				// walk never follows one out of configs/ into live app data.
				const stat = fs.lstatSync(fullPath);
				if (stat.isDirectory()) {
					walk(fullPath);
				} else if (stat.isFile()) {
					const ext = path.extname(file).toLowerCase();
					if ([".json", ".toml", ".jsonc", ".yaml", ".yml"].includes(ext)) {
						try {
							let content = fs.readFileSync(fullPath, "utf8");
							let modified = false;
							if (content.includes(home)) {
								content = content.split(home).join("$HOME");
								modified = true;
							}
							if ((ext === ".json" || ext === ".jsonc" || ext === ".toml") && content.includes("\x27$HOME")) {
								content = content.replace(/\x27\$HOME\/([^\x27]*)\x27/g, `"$HOME/$1"`);
								modified = true;
							}
							if (modified) {
								fs.writeFileSync(fullPath, content, "utf8");
								console.log("Sanitized: " + path.relative(process.cwd(), fullPath));
							}
							if (ext === ".json" || ext === ".jsonc") {
								let parsed;
								try {
									const jsonText = content.replace(/\/\*[\s\S]*?\*\/|([^\\:]|^)\/\/.*$/gm, "$1");
									parsed = JSON.parse(jsonText);
								} catch (e) {}
								if (parsed) {
									const relativePath = path.relative(process.cwd(), fullPath);
									const isMcpFile = file.includes("mcp") ||
										(file === "config.json" && relativePath.includes("configs/devin/")) ||
										(file === "settings.json" && (relativePath.includes("configs/kiro/") || relativePath.includes("configs/qodercli/")));
									if (isMcpFile && (!parsed.mcpServers || typeof parsed.mcpServers !== "object")) {
										console.warn("\x1b[33mWarning: " + relativePath + " is missing a valid \"mcpServers\" object!\x1b[0m");
									}
								}
							}
						} catch (e) {
							console.error("Failed to sanitize " + fullPath + ": " + e.message);
						}
					}
				}
			}
		}
		walk(process.argv[process.argv.length - 1]);
	' "$target_dir"
}

main() {
	echo "╔══════════════════════════════════════════════════════════╗"
	echo "║         Config Generator                                 ║"
	echo "║   Copy user configs TO this repository                   ║"
	echo "╚══════════════════════════════════════════════════════════╝"
	echo

	if [ "$DRY_RUN" = true ]; then
		log_warning "DRY RUN MODE - No changes will be made"
		echo
	fi

	log_info "Generating configs from user directories..."
	echo

	generate_claude_configs
	echo

	generate_opencode_configs
	echo

	generate_fx_configs
	echo

	generate_muse_configs
	echo

	generate_amp_configs
	echo

	generate_codex_configs
	echo

	generate_kimi_code_configs
	echo

	generate_gemini_configs
	echo

	generate_antigravity_configs
	echo

	generate_kilo_configs
	echo

	generate_reasonix_configs
	echo

	generate_pi_configs
	echo
	generate_pi_roam_configs
	echo
	generate_omp_configs
	echo
	generate_zaly_configs
	echo

	generate_commandcode_configs
	echo

	generate_copilot_configs
	echo

	generate_cursor_configs
	echo

	generate_conductor_configs
	echo

	generate_factory_configs
	echo

	generate_orca_configs
	echo

	generate_cline_configs
	echo

	generate_grok_configs
	echo

	generate_mimo_configs
	echo

	generate_ctx_configs
	echo

	generate_hunk_configs
	echo

	generate_qodercli_configs
	echo

	generate_deepseek_harness_configs
	echo

	generate_kiro_configs
	echo

	generate_delta_configs
	echo

	generate_codiff_configs
	echo

	generate_openmausbot_configs
	echo

	generate_omniroute_configs
	echo

	generate_devin_configs
	echo

	generate_best_practices
	echo

	generate_memory_md
	echo

	generate_ai_launcher_configs
	echo

	sanitize_absolute_paths
	echo

	# Restore canonical guidance after exports from older home-directory profiles.
	execute_quoted bash "$SCRIPT_DIR/scripts/sync-token-efficiency.sh"
	echo

	log_success "Config generation complete!"
	echo
	echo "Review changes with: git diff"
	echo "Commit changes with: git add . && git commit -m 'Update configs'"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
	main
fi
