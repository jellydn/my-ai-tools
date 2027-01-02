#!/bin/bash
# Shared utilities for my-ai-tools scripts
# Source this file using: source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

# Color definitions
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Detect OS (Windows vs Unix-like)
IS_WINDOWS=false
_detect_os() {
	# Use uname (POSIX) instead of $OSTYPE (bash). Also check MSYSTEM for Git Bash / MSYS2.
	_uname_s=$(uname -s 2>/dev/null || echo "")
	case "$_uname_s" in
	MINGW* | MSYS* | CYGWIN* | Windows*) return 0 ;;
	esac
	if [ -n "$MSYSTEM" ]; then
		case "$MSYSTEM" in
		MINGW* | MSYS* | CLANG*) return 0 ;;
		esac
	fi
	return 1
}
_detect_os && IS_WINDOWS=true

# Path helper functions for cross-platform compatibility

# Normalize path to use forward slashes (Unix-style)
# Usage: normalize_path "path/with\slashes"
normalize_path() {
	local path="$1"
	# Replace backslashes with forward slashes (for Windows paths)
	path=$(printf '%s' "$path" | sed 's/\\/\//g')
	# Remove duplicate slashes, but skip URLs (://) and UNC paths (// at start)
	case "$path" in
		*://* | //*) ;;
		*)
			# Replace all // with / (repeat until no more consecutive slashes)
			while case "$path" in *//*) true ;; *) false ;; esac; do
				path=$(printf '%s' "$path" | sed 's|//|/|g')
			done
			;;
	esac
	# Remove trailing slashes (except for root paths like / or C:/)
	if [ "$path" != "/" ]; then
		case "$path" in
			[A-Za-z]:/) ;;
			*) path="${path%/}" ;;
		esac
	fi
	echo "$path"
}

# Get platform-specific temp directory
# Usage: get_temp_dir
get_temp_dir() {
	local temp_dir=""

	if [ -n "$TMPDIR" ]; then
		temp_dir="$TMPDIR"
	elif [ "$IS_WINDOWS" = true ] && [ -n "$TEMP" ]; then
		if command -v cygpath &>/dev/null; then
			temp_dir=$(cygpath -u "$TEMP" 2>/dev/null || printf '%s' "$TEMP")
		else
			temp_dir=$(normalize_path "$TEMP")
			case "$temp_dir" in
			[A-Za-z]:/*) temp_dir="/tmp" ;;
			esac
		fi
	else
		temp_dir="/tmp"
	fi

	echo "$temp_dir"
}

# Get platform-specific Reasonix home directory
# Usage: get_reasonix_dir
get_reasonix_dir() {
	if [ "$IS_WINDOWS" = true ] && [ -n "${APPDATA:-}" ]; then
		normalize_path "$APPDATA/reasonix"
	else
		echo "$HOME/.reasonix"
	fi
}

# Get Delta's platform-specific settings directory. Personal rules and provider
# credentials always live in ~/.config/delta, independently of this path.
# Usage: get_delta_settings_dir
get_delta_settings_dir() {
	if [ -n "${DELTA_CONFIG_DIR:-}" ]; then
		normalize_path "$DELTA_CONFIG_DIR"
	elif [ "$IS_WINDOWS" = true ] && [ -n "${APPDATA:-}" ]; then
		normalize_path "$APPDATA/delta"
	elif [ "$(uname -s 2>/dev/null || echo "")" = "Darwin" ]; then
		echo "$HOME/Library/Application Support/delta"
	else
		echo "${XDG_CONFIG_HOME:-$HOME/.config}/delta"
	fi
}

# Pi Roam's family config folder (AGENTS.md, mcp.json, skills/, prompts/, plugins/).
# macOS ignores XDG_CONFIG_HOME; elsewhere Roam honors it only when absolute.
get_pi_roam_config_dir() {
	local xdg="${XDG_CONFIG_HOME:-}"
	if [ "$(uname -s 2>/dev/null || echo "")" != "Darwin" ] && [ "${xdg#/}" != "$xdg" ]; then
		echo "$xdg/pi"
	else
		echo "$HOME/.config/pi"
	fi
}

# Quote a path if it contains spaces or special characters
# Usage: quote_path "path with spaces"
quote_path() {
	local path="$1"
	case "$path" in
	*[\ \'\"]*)
		path=$(printf '%s' "$path" | sed 's/"/\\"/g')
		echo "\"$path\""
		;;
	*)
		echo "$path"
		;;
	esac
}

# Expand and normalize a path (resolves ~ and normalizes slashes)
# Usage: expand_path "~/path" -> "/home/user/path"
expand_path() {
	local path="$1"
	case "$path" in
		~*) path="$HOME${path#?}" ;;
	esac
	normalize_path "$path"
}

# Convert path between Unix and Windows formats
# Usage: convert_path "unix|windows" "path"
convert_path() {
	local direction="$1"
	local path="$2"
	local cygpath_flag=""

	case "$direction" in
	unix) cygpath_flag="-u" ;;
	windows) cygpath_flag="-w" ;;
	*)
		echo "$path"
		return 1
		;;
	esac

	if command -v cygpath &>/dev/null; then
		cygpath "$cygpath_flag" "$path" 2>/dev/null || echo "$path"
	else
		echo "$path"
	fi
}

# Convert Windows path to Unix-style path (for MSYS/Cygwin)
to_unix_path() {
	convert_path "unix" "$1"
}

# Convert Unix path to Windows-style path (for MSYS/Cygwin)
to_windows_path() {
	convert_path "windows" "$1"
}

# Safe basename extraction that handles edge cases
# Usage: safe_basename "/path/to/file.txt" -> "file.txt"
safe_basename() {
	local path="$1"
	if [ -z "$path" ]; then
		echo ""
		return 1
	fi
	basename "$path" 2>/dev/null || echo "${path##*/}"
}

# Safe dirname extraction that handles edge cases
# Usage: safe_dirname "/path/to/file.txt" -> "/path/to"
safe_dirname() {
	local path="$1"
	if [ -z "$path" ]; then
		echo ""
		return 1
	fi
	dirname "$path" 2>/dev/null || echo "${path%/*}"
}

# Detect tool installation with optional detailed status output
# Usage: detect_tool [--detailed] "tool_name" "config_dir" "alt_config_dir"
# Returns: 0 if detected, 1 if missing
# Outputs: "command", "directory", or "missing" when --detailed is used
detect_tool() {
	local detailed=false
	if [ "$1" = "--detailed" ]; then
		detailed=true
		shift
	fi

	local tool_name="$1"
	local config_dir="${2:-}"
	local alt_config_dir="${3:-}"

	# Priority 1: Check if command is available
	if command -v "$tool_name" &>/dev/null; then
		if [ "$detailed" = true ]; then
			echo "command"
		fi
		return 0
	fi

	# Priority 2: Check config paths. Use positional parameters (set --) instead
	# of a bash array so this works under dash and other strict POSIX shells.
	set --
	[ -n "$config_dir" ] && set -- "$@" "$config_dir"
	[ -n "$alt_config_dir" ] && set -- "$@" "$alt_config_dir"

	for dir in "$@"; do
		local expanded_dir
		expanded_dir=$(expand_path "$dir")
		if [ -d "$expanded_dir" ] || [ -f "$expanded_dir" ]; then
			if [ "$detailed" = true ]; then
				if [ -d "$expanded_dir" ]; then
					echo "directory"
				else
					echo "file"
				fi
			fi
			return 0
		fi
	done

	if [ "$detailed" = true ]; then
		echo "missing"
	fi
	return 1
}

# Get a safe temporary file path with unique name
# Usage: make_temp_file "prefix" "extension"
make_temp_file() {
	local prefix="${1:-ai-tools}"
	local ext="${2:-tmp}"
	local temp_dir
	temp_dir=$(get_temp_dir)
	echo "${temp_dir}/${prefix}-$(date +%s)-$$.$ext"
}

# Get a safe temporary directory path
# Usage: make_temp_dir "prefix"
make_temp_dir() {
	local prefix="${1:-ai-tools}"
	local temp_dir
	temp_dir=$(get_temp_dir)
	echo "${temp_dir}/${prefix}-$(date +%s)-$$"
}

# Logging functions
# Output to stderr to avoid interfering with command substitution.
# Use printf '%b' (POSIX) instead of echo -e (bash) to interpret backslash escapes.
log_info() {
	printf '%b\n' "${BLUE}ℹ ${NC}$1" >&2
}

log_success() {
	printf '%b\n' "${GREEN}✓${NC} $1" >&2
}

log_warning() {
	printf '%b\n' "${YELLOW}⚠${NC} $1" >&2
}

log_error() {
	printf '%b\n' "${RED}✗${NC} $1" >&2
}

# Execute function (for dry-run support)
# SECURITY NOTE: Uses eval() - ensure all inputs are properly quoted
# For commands with paths (which may contain spaces), use execute_quoted() instead
# Usage: execute "simple-command-without-paths"
execute() {
	if [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] $1"
	else
		eval "$1"
	fi
}

# Execute function that quotes paths automatically
# Usage: execute_quoted mkdir -p "$dest_dir"
execute_quoted() {
	if [ "$DRY_RUN" = true ]; then
		# Build display string for logging
		local cmd_str=""
		local display_arg
		for arg in "$@"; do
			case "$arg" in
			*[\"\'[:space:]]*)
				display_arg=$(printf '%s' "$arg" | sed 's/"/\\"/g')
				cmd_str="$cmd_str \"$display_arg\""
				;;
			*)
				cmd_str="$cmd_str $arg"
				;;
			esac
		done
		log_info "[DRY RUN] $cmd_str"
	else
		# Execute directly without eval - much safer for paths with spaces
		"$@"
	fi
}

# Download and verify a file with SHA-256 (if available)
# Usage: download_and_verify_file "url" "expected_sha256" "description"
download_and_verify_file() {
	local url="$1"
	local expected_sha256="$2"
	local description="$3"

	local tmpdir
	tmpdir=$(get_temp_dir)
	local temp_file
	temp_file="${tmpdir}/download-$(date +%s)-$$"

	log_info "Downloading $description..."
	local attempt=1 download_status download_error retry_download
	while true; do
		# The body goes to -o; capture only this attempt's stderr, not stdout.
		if download_error=$(execute_quoted curl -fsSL --connect-timeout 15 --max-time 120 "$url" -o "$temp_file" 2>&1 >/dev/null); then
			download_status=0
		else
			download_status=$?
		fi
		[ -z "$download_error" ] || printf '%s\n' "$download_error" >&2
		[ "$download_status" -ne 0 ] || break
		# Retry only read-only transfers, never the downloaded installer itself.
		retry_download=false
		case "$download_status" in
		7 | 18 | 28 | 52 | 56) retry_download=true ;;
		35)
			if printf '%s\n' "$download_error" | LC_ALL=C grep -Ei 'connection (was )?reset' >/dev/null; then
				retry_download=true
			fi
			;;
		esac
		if [ "$retry_download" = true ] && [ "$attempt" -lt 3 ]; then
			log_warning "$description download failed (curl $download_status); retrying ($attempt/2)"
			sleep "$attempt"
			attempt=$((attempt + 1))
			continue
		fi
		log_error "Failed to download $description (curl $download_status, $attempt attempt(s))"
		execute_quoted rm -f "$temp_file"
		return 1
	done

	if [ -n "$expected_sha256" ]; then
		local actual_sha256
		if command -v sha256sum &>/dev/null; then
			actual_sha256=$(sha256sum "$temp_file" 2>/dev/null | cut -d' ' -f1)
		elif command -v shasum &>/dev/null; then
			actual_sha256=$(shasum -a 256 "$temp_file" 2>/dev/null | cut -d' ' -f1)
		else
			log_error "SHA-256 verification requires sha256sum or shasum"
			execute_quoted rm -f "$temp_file"
			return 1
		fi
		if [ "$actual_sha256" != "$expected_sha256" ]; then
			log_error "Checksum verification failed for $description"
			log_error "Expected: $expected_sha256"
			log_error "Actual: $actual_sha256"
			execute_quoted rm -f "$temp_file"
			return 1
		fi
		log_success "Checksum verified for $description"
	fi

	echo "$temp_file"
}

# Execute external installer script with verification
# Usage: execute_installer "url" "sha256" "description" "install_args..."
execute_installer() {
	local url="$1"
	local expected_sha256="$2"
	shift 2
	local description="$1"
	shift
	# Remaining positional parameters are the install args. Use "$@" directly
	# instead of a bash array so this works under dash and other strict POSIX shells.

	if [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] Would execute installer from: $url"
		return 0
	fi

	# Ensure TMPDIR is set to avoid cross-device link errors
	local tmp_dir="${HOME}/.claude/tmp"
	if ! mkdir -p "$tmp_dir" 2>/dev/null; then
		tmp_dir=$(get_temp_dir)
		mkdir -p "$tmp_dir" 2>/dev/null || tmp_dir="/tmp"
	fi
	export TMPDIR="$tmp_dir"

	local temp_script
	temp_script=$(download_and_verify_file "$url" "$expected_sha256" "$description") || return 1
	if [ -z "$temp_script" ]; then
		return 1
	fi

	local result=0
	if execute_quoted chmod +x "$temp_script"; then
		"$temp_script" "$@" || result=$?
	else
		result=1
	fi
	execute_quoted rm -f "$temp_script"
	return $result
}

# Clean up old backup directories, keeping only the most recent N backups
# Usage: cleanup_old_backups [max_backups]
cleanup_old_backups() {
	local max_backups="${1:-5}"

	if [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] Would clean up backups (keep $max_backups most recent)"
		return 0
	fi

	# Find all backup directories and sort by modification time (newest first)
	# Uses ls -t which is cross-platform (works on both GNU and BSD/macOS)
	local old_backups
	old_backups=$(ls -dt "$HOME"/ai-tools-backup-* 2>/dev/null | tail -n +$((max_backups + 1)))

	if [ -n "$old_backups" ]; then
		for backup_dir in $old_backups; do
			if [ -d "$backup_dir" ]; then
				rm -rf "$backup_dir" # conventions-ok: DRY_RUN handled above
				log_info "Cleaned up old backup: $backup_dir"
			fi
		done
	fi
}

# Validate JSON file syntax
# Usage: validate_json "filepath"
# Returns: 0 if valid, 1 if invalid
validate_json() {
	local filepath="$1"

	if [ ! -f "$filepath" ]; then
		log_error "File not found: $filepath"
		return 1
	fi

	if command -v jq &>/dev/null; then
		if jq empty "$filepath" 2>/dev/null; then
			return 0
		else
			log_error "Invalid JSON in: $filepath"
			return 1
		fi
	else
		log_warning "jq not available, skipping JSON validation for: $filepath"
		return 0
	fi
}

# Validate YAML file syntax with detailed error reporting
# Usage: validate_yaml "filepath"
# Returns: 0 if valid, 1 if invalid
validate_yaml() {
	local filepath="$1"
	local validator_found=false

	if [ ! -f "$filepath" ]; then
		log_error "File not found: $filepath"
		return 1
	fi

	# Try validators in order of preference
	if command -v python3 &>/dev/null; then
		if python3 -c 'import yaml' >/dev/null 2>&1; then
			validator_found=true
			if FILEPATH="$filepath" python3 -c 'import os, yaml; yaml.safe_load(open(os.environ["FILEPATH"]))' 2>/dev/null; then
				log_success "YAML validated: $filepath (Python/PyYAML)"
				return 0
			fi
		fi
	fi

	if command -v yq &>/dev/null; then
		validator_found=true
		if yq '.' "$filepath" 2>/dev/null; then
			log_success "YAML validated: $filepath (yq)"
			return 0
		fi
	fi

	if command -v ruby &>/dev/null; then
		validator_found=true
		if FILEPATH="$filepath" ruby -ryaml -e 'YAML.safe_load(File.read(ENV.fetch("FILEPATH")))' 2>/dev/null; then
			log_success "YAML validated: $filepath (Ruby)"
			return 0
		fi
	fi

	if [ "$validator_found" = true ]; then
		log_error "Invalid YAML in: $filepath"
		return 1
	fi

	log_warning "No YAML validator available (python3/pyyaml, yq, or ruby), skipping YAML validation for: $filepath"
	return 0
}

# Validate TOML file syntax with detailed error reporting
# Usage: validate_toml "filepath"
# Returns: 0 if valid, 1 if invalid
validate_toml() {
	local filepath="$1"

	if [ ! -f "$filepath" ]; then
		log_error "File not found: $filepath"
		return 1
	fi

	if command -v python3 &>/dev/null; then
		if python3 -c 'import tomllib' >/dev/null 2>&1; then
			if FILEPATH="$filepath" python3 -c 'import os, tomllib; tomllib.loads(open(os.environ["FILEPATH"]).read())' 2>/dev/null; then
				log_success "TOML validated: $filepath (Python/tomllib)"
				return 0
			else
				log_error "Invalid TOML in: $filepath"
				return 1
			fi
		elif python3 -c 'import tomli' >/dev/null 2>&1; then
			if FILEPATH="$filepath" python3 -c 'import os, tomli; tomli.loads(open(os.environ["FILEPATH"]).read())' 2>/dev/null; then
				log_success "TOML validated: $filepath (Python/tomli)"
				return 0
			else
				log_error "Invalid TOML in: $filepath"
				return 1
			fi
		fi
	fi

	if command -v taplo &>/dev/null; then
		if taplo check "$filepath" 2>/dev/null; then
			log_success "TOML validated: $filepath (taplo)"
			return 0
		else
			log_error "Invalid TOML in: $filepath"
			return 1
		fi
	fi

	log_warning "No TOML validator available (python3 tomllib/tomli or taplo), skipping TOML validation for: $filepath"
	return 0
}

# Validate config file based on extension
# Usage: validate_config "filepath"
# Returns: 0 if valid or validation skipped, 1 if invalid
validate_config() {
	local filepath="$1"
	local extension="${filepath##*.}"

	case "$extension" in
	json)
		validate_json "$filepath"
		return $?
		;;
	yaml | yml)
		validate_yaml "$filepath"
		return $?
		;;
	toml)
		validate_toml "$filepath"
		return $?
		;;
	*)
		log_info "Skipping validation for: $filepath (unsupported type: $extension)"
		return 0
		;;
	esac
}

# Run commands in parallel with controlled concurrency
# Usage: run_parallel "max_jobs" "cmd1" "cmd2" "cmd3" ...
run_parallel() {
	local max_jobs="${1:-4}"
	shift

	if [ "$DRY_RUN" = true ]; then
		log_info "[DRY RUN] Would run parallel commands: $*"
		return 0
	fi

	# POSIX: use "$@" directly for commands and a temp file for PIDs (no bash arrays).
	local running=0
	local _pids_file
	_pids_file=$(make_temp_file "pids" "list")
	: > "$_pids_file"

	for cmd in "$@"; do
		[ -z "$cmd" ] && continue
		(eval "$cmd") &
		printf '%s\n' "$!" >> "$_pids_file"
		running=$((running + 1))

		if [ "$running" -ge "$max_jobs" ]; then
			# Wait for the oldest job to complete, then drop it from the queue.
			local _oldest_pid
			_oldest_pid=$(head -n 1 "$_pids_file")
			wait "$_oldest_pid" 2>/dev/null || true
			tail -n +2 "$_pids_file" > "$_pids_file.tmp"
			mv "$_pids_file.tmp" "$_pids_file"
			running=$((running - 1))
		fi
	done

	# Wait for remaining jobs
	if [ -s "$_pids_file" ]; then
		while IFS= read -r pid; do
			wait "$pid" 2>/dev/null || true
		done < "$_pids_file"
	fi
	rm -f "$_pids_file"
}

# Generic interactive installer helper
# Handles auto-install (--yes), interactive prompts, and non-interactive modes
# Usage: run_installer "tool_name" "install_command" "check_command" "version_command"
run_installer() {
	local tool_name="$1"
	local install_cmd="$2"
	local check_cmd="${3:-}"
	local version_cmd="${4:-}"

	_install() {
		log_info "Installing $tool_name..."
		if eval "$check_cmd" &>/dev/null; then
			local installed_version=""
			[ -n "$version_cmd" ] && installed_version=$($version_cmd 2>/dev/null) || installed_version=""
			if [ -n "$installed_version" ]; then
				log_warning "$tool_name is already installed ($installed_version)"
			else
				log_warning "$tool_name is already installed"
			fi
		else
			if eval "$install_cmd"; then
				log_success "$tool_name installed"
			else
				log_error "$tool_name installation failed"
				return 1
			fi
		fi
	}

	if [ "$YES_TO_ALL" = true ]; then
		log_info "Auto-accepting $tool_name installation (--yes flag)"
		_install
	elif [ -t 0 ]; then
		if prompt_yn "Do you want to install $tool_name"; then
			_install
		else
			log_warning "Skipping $tool_name installation"
		fi
	else
		log_info "Installing $tool_name (non-interactive mode)..."
		_install
	fi
}

# Prompt user for y/n response with proper input handling
# Returns: 0 if user answered 'y' or 'Y', 1 otherwise (including empty/Enter)
# Usage: if prompt_yn "Your question?"; then ... fi
prompt_yn() {
	local prompt="$1"
	local response

	if [ ! -t 0 ]; then
		return 1
	fi

	# Read a full line. A one-byte read (dd/read -n 1) leaves the Enter key
	# in stdin, so the next prompt_yn sees a blank answer and skips.
	printf '%s (y/n) ' "$prompt" >&2
	IFS= read -r response || return 1
	response=$(printf '%s' "$response" | tr -d '\r')

	case "$response" in
		[Yy] | [Yy][Ee][Ss]) return 0 ;;
		*) return 1 ;;
	esac
}

# Transaction tracking for rollback support
TRANSACTION_LOG="/tmp/ai-tools-transaction-$$.log"
TRANSACTION_ACTIVE=false

# Start a transaction (records actions for potential rollback)
start_transaction() {
	TRANSACTION_ACTIVE=true
	: >"$TRANSACTION_LOG"
	log_info "Transaction started (actions logged to $TRANSACTION_LOG)"
}

# Record an action for potential rollback
# Usage: record_action "action_type" "target" "backup_command" "restore_command"
record_action() {
	local action_type="$1"
	local target="$2"
	local backup_cmd="$3"
	local restore_cmd="$4"

	if [ "$TRANSACTION_ACTIVE" = true ] && [ "$DRY_RUN" = false ]; then
		echo "$action_type|$target|$backup_cmd|$restore_cmd" >>"$TRANSACTION_LOG"
	fi
}

# Rollback all actions in the transaction log
rollback_transaction() {
	if [ ! -f "$TRANSACTION_LOG" ] || [ ! -s "$TRANSACTION_LOG" ]; then
		log_info "No transaction to rollback"
		return 0
	fi

	log_warning "Rolling back transaction..."
	local count=0

	# Read actions in reverse order (LIFO). Use a temp file because the loop
	# runs in the current shell (a pipe would put it in a subshell and lose $count).
	local _reversed_log
	_reversed_log=$(make_temp_file "rollback" "log")
	tac "$TRANSACTION_LOG" > "$_reversed_log"
	while IFS='|' read -r action_type target backup_cmd restore_cmd; do
		if [ -n "$action_type" ]; then
			log_info "Rolling back: $action_type on $target"
			eval "$restore_cmd" 2>/dev/null || true
			count=$((count + 1))
		fi
	done < "$_reversed_log"
	rm -f "$_reversed_log"

	log_success "Rolled back $count actions"
}

# End transaction (clears log on success)
end_transaction() {
	if [ "$TRANSACTION_ACTIVE" = true ]; then
		rm -f "$TRANSACTION_LOG"
		TRANSACTION_ACTIVE=false
		log_info "Transaction committed"
	fi
}

# Helper: Safely copy a directory, handling "Text file busy" errors
# Usage: safe_copy_dir "source_dir" "dest_dir"
safe_copy_dir() {
	local source_dir="$1"
	local dest_dir="$2"
	local skipped=0
	local errors=0

	if [ "${DRY_RUN:-false}" = true ]; then
		log_info "[DRY RUN] Would copy $source_dir to $dest_dir"
		return 0
	fi

	if ! mkdir -p "$(dirname "$dest_dir")" 2>/dev/null; then
		log_warning "Failed to create destination directory: $(dirname "$dest_dir")"
		return 1
	fi

	# Directories to exclude from copies
	local -a exclude_dirs=(
		"node_modules" "plugins" "projects" "debug" "sessions" ".git"
		"cache" "extensions" "chats" "antigravity" "antigravity-browser-profile"
		"log" "logs" "tmp" "vendor_imports" "file-history" "ai-tracking"
	)

	# Prefer rsync when available
	if command -v rsync &>/dev/null; then
		local -a rsync_excludes=()
		for dir in "${exclude_dirs[@]}"; do
			rsync_excludes+=(--exclude "$dir" --exclude "$dir/**")
		done
		rsync_excludes+=(--exclude "*.sqlite" --exclude "*.sqlite-wal" --exclude "*.sqlite-shm")
		if rsync -a --ignore-errors "${rsync_excludes[@]}" "$source_dir/" "$dest_dir/" 2>/dev/null; then
			return 0
		fi
	fi

	# Fallback: manual copy
	local prune_expr=""
	for dir in "${exclude_dirs[@]}"; do
		prune_expr="$prune_expr -name $dir -o"
	done
	prune_expr="${prune_expr% -o}"

	mkdir -p "$dest_dir"
	# Don't prune the source root itself, only matching subdirectories.
	# This prevents pruning when the source directory is named after an
	# excluded directory (e.g. amp/plugins).
	# POSIX: use temp file instead of process substitution so the loop runs in the current shell
	local _find_list
	_find_list=$(make_temp_file "safe-copy-find" "list")
	find "$source_dir" -type d \( $prune_expr ! -path "$source_dir" \) -prune -o -type f -print 2>/dev/null > "$_find_list"
	while IFS= read -r file; do
		case "$file" in *.sqlite | *.sqlite-wal | *.sqlite-shm) continue ;; esac
		local rel_path="${file#"$source_dir"/}"
		local dest_file="$dest_dir/$rel_path"
		mkdir -p "$(dirname "$dest_file")"
		if ! cp "$file" "$dest_file" 2>/dev/null; then
			errors=$((errors + 1))
			skipped=$((skipped + 1))
			[ "${VERBOSE:-false}" = true ] && log_warning "Skipped busy file: $rel_path"
		fi
	done < "$_find_list"
	rm -f "$_find_list"

	[ "${VERBOSE:-false}" = true ] && [ $skipped -gt 0 ] && log_info "Skipped $skipped busy file(s)"
	return 0
}

# Cleanup plugin cache with proper error handling
# Usage: cleanup_plugin_cache "cli_tool" "plugin_name"
# Returns: 0 on success or if directory doesn't exist, 1 on permission/other errors
cleanup_plugin_cache() {
	local cli_tool="$1"
	local plugin_name="$2"
	local cache_dir="$HOME/.${cli_tool}/plugins/cache/${plugin_name}"

	if [ ! -d "$cache_dir" ]; then
		return 0
	fi

	# Dry-run guard
	if [ "${DRY_RUN:-false}" = true ]; then
		log_info "[DRY RUN] Would clean up ${cli_tool} cache for ${plugin_name}"
		return 0
	fi

	# Perform deletion with proper error handling
	local err_output=""

	if ! err_output=$(rm -rf "$cache_dir" 2>&1); then
		if echo "$err_output" | grep -qi "permission denied"; then
			log_warning "Permission denied cleaning up ${cli_tool} cache for ${plugin_name}"
		elif echo "$err_output" | grep -qi "read-only"; then
			log_warning "Read-only filesystem: cannot clean up ${cli_tool} cache for ${plugin_name}"
		elif echo "$err_output" | grep -qi "busy"; then
			log_warning "Cache directory busy: ${plugin_name} (may be in use)"
		else
			log_warning "Failed to clean up ${cli_tool} cache for ${plugin_name}: $err_output"
		fi
		return 1
	fi

	return 0
}

# Detect if running in non-interactive mode
# Usage: is_non_interactive
# Returns: 0 if non-interactive, 1 if interactive
is_non_interactive() {
	if [ -n "${CI:-}" ]; then
		return 0
	fi

	if [ ! -t 0 ] && [ ! -t 1 ]; then
		return 0
	fi

	if [ -p /dev/stdin ] && [ ! -t 0 ]; then
		return 0
	fi

	return 1
}

# Validate config file with full schema validation if available
# Usage: validate_config_with_schema "filepath"
# Returns: 0 if valid or validation skipped, 1 if invalid
validate_config_with_schema() {
	local filepath="$1"

	# First perform basic syntax validation
	if ! validate_config "$filepath"; then
		return 1
	fi

	# Then perform schema validation if applicable (for JSON files with $schema field)
	local extension="${filepath##*.}"
	if [ "$extension" != "json" ]; then
		return 0
	fi

	# Check if file has a $schema field
	local schema_url
	schema_url=$(jq -r '.["$schema"] // empty' "$filepath" 2>/dev/null)
	[ -z "$schema_url" ] && return 0

	log_info "Found schema reference: $schema_url"
	_validate_with_json_schema "$filepath" "$schema_url"
}

# Internal: Validate JSON against schema URL using available tools
# Usage: _validate_with_json_schema "filepath" "schema_url"
_validate_with_json_schema() {
	local filepath="$1"
	local schema_url="$2"

	# Try check-jsonschema first
	local validation_output=""
	if command -v check-jsonschema &>/dev/null; then
		if validation_output=$(check-jsonschema --schemafile "$schema_url" "$filepath" 2>&1); then
			log_success "Schema validation passed: $filepath (check-jsonschema)"
			return 0
		fi
		log_error "Schema validation failed: $filepath"
		[ -n "$validation_output" ] && log_error "$validation_output"
		return 1
	fi

	# Try ajv-cli
	if command -v ajv &>/dev/null; then
		local temp_schema
		temp_schema=$(make_temp_file "schema" "json")
		if curl -fsSL "$schema_url" -o "$temp_schema" 2>/dev/null; then
			if validation_output=$(ajv validate -s "$temp_schema" -d "$filepath" 2>&1); then
				log_success "Schema validation passed: $filepath (ajv)"
				rm -f "$temp_schema"
				return 0
			fi
			log_error "Schema validation failed: $filepath"
			[ -n "$validation_output" ] && log_error "$validation_output"
			rm -f "$temp_schema"
			return 1
		fi
		log_warning "Could not download schema: $schema_url"
		rm -f "$temp_schema"
		return 0
	fi

	# Try python with jsonschema
	if command -v python3 &>/dev/null && python3 -c "import jsonschema" 2>/dev/null; then
		local temp_schema
		temp_schema=$(make_temp_file "schema" "json")
		if curl -fsSL "$schema_url" -o "$temp_schema" 2>/dev/null; then
			if validation_output=$(python3 -c "
import json
import jsonschema
with open('$temp_schema') as s:
    schema = json.load(s)
with open('$filepath') as f:
    data = json.load(f)
jsonschema.validate(data, schema)
" 2>&1); then
				log_success "Schema validation passed: $filepath (python-jsonschema)"
				rm -f "$temp_schema"
				return 0
			fi
			log_error "Schema validation failed: $filepath"
			[ -n "$validation_output" ] && log_error "$validation_output"
			rm -f "$temp_schema"
			return 1
		fi
		log_warning "Could not download schema: $schema_url"
		rm -f "$temp_schema"
		return 0
	fi

	log_info "No schema validator available (install check-jsonschema, ajv-cli, or python-jsonschema)"
	log_info "Skipping schema validation for: $filepath"
	return 0
}
