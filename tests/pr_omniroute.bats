#!/usr/bin/env bats
# Tests for OmniRoute support.

load helpers

CLI_SH="$REPO_ROOT/cli.sh"
GENERATE_SH="$REPO_ROOT/generate.sh"
LIB_INSTALL="$REPO_ROOT/lib/install.sh"
LIB_OMNIROUTE="$REPO_ROOT/lib/install-omniroute.sh"
README="$REPO_ROOT/TOOL_REFERENCE.md"

setup() {
	# A developer's real OmniRoute settings must never leak into the fixtures.
	unset OMNIROUTE_DATA_DIR
	unset OMNIROUTE_EXPORT
}

@test "OmniRoute scaffold exists and does not ship private state" {
	[ -f "$REPO_ROOT/configs/omniroute/README.md" ]
	# The database and encryption key must never be committed, even after
	# generate populates the managed export files.
	[ ! -e "$REPO_ROOT/configs/omniroute/storage.sqlite" ]
	[ ! -e "$REPO_ROOT/configs/omniroute/.env" ]
	[ ! -e "$REPO_ROOT/configs/omniroute/backup-info.json" ]
}

@test "OmniRoute installer is registered and documented" {
	run grep -F '"omniroute:install_omniroute"' "$CLI_SH"
	[ "$status" -eq 0 ]
	run grep -F 'source "$(dirname "${BASH_SOURCE[0]}")/install-omniroute.sh"' "$LIB_INSTALL"
	[ "$status" -eq 0 ]
	run grep -F 'install_npm_tool "OmniRoute" "omniroute" "omniroute"' "$LIB_OMNIROUTE"
	[ "$status" -eq 0 ]
	run grep -F 'OMNIROUTE_EXPORT' "$GENERATE_SH"
	[ "$status" -eq 0 ]
}

@test "the omniroute binary and the data directory are detected independently" {
	run grep -F 'command -v omniroute' "$LIB_OMNIROUTE"
	[ "$status" -eq 0 ]
	# The data directory being present must not be read as "installed".
	run grep -F '[ -d "$HOME/.omniroute" ]' "$LIB_OMNIROUTE"
	[ "$status" -ne 0 ]
}

@test "OmniRoute is off the default -y allowlist and installs only on explicit opt-in" {
	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		tool_allowed omniroute
		' _ "$REPO_ROOT"
	[ "$status" -ne 0 ]

	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		TOOL_ALLOWLIST_YES+=(omniroute)
		tool_allowed omniroute
		' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]

	# A default -y run must not attempt the installer.
	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		for entry in "${INSTALL_SEQUENCE[@]}"; do
			eval "${entry#*:}() { echo ATTEMPT:${entry%%:*}; }"
		done
		run_install_sequence
		' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" != *"ATTEMPT:omniroute"* ]]
	[[ "$output" == *"Skipping omniroute installer (not in -y allowlist)"* ]]

	# An explicit opt-in runs it.
	run bash -c '
		source "$1/cli.sh"
		YES_TO_ALL=true
		TOOL_ALLOWLIST_YES+=(omniroute)
		for entry in "${INSTALL_SEQUENCE[@]}"; do
			eval "${entry#*:}() { echo ATTEMPT:${entry%%:*}; }"
		done
		run_install_sequence
		' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[ "$(grep -c '^ATTEMPT:omniroute$' <<<"$output")" -eq 1 ]
}

@test "install_omniroute skips the npm install when omniroute is already on PATH" {
	run bash -c '
		bin=$(mktemp -d)
		trap '\''rm -rf "$bin"'\'' EXIT
		printf "#!/bin/sh\necho 3.8.55\n" >"$bin/omniroute"
		chmod +x "$bin/omniroute"
		PATH="$bin:$PATH"
		source "$1/cli.sh"
		install_npm_tool() { echo NPM_INSTALL_ATTEMPTED; }
		install_omniroute
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"OmniRoute already installed"* ]]
	[[ "$output" != *"NPM_INSTALL_ATTEMPTED"* ]]
}

@test "install_omniroute returns the npm install failure" {
	run bash -c '
		bin=$(mktemp -d)
		trap '\''rm -rf "$bin"'\'' EXIT
		PATH="$bin:/usr/bin:/bin"
		source "$1/cli.sh"
		install_npm_tool() { return 1; }
		# run_install_sequence calls installers as a condition, where set -e
		# does not apply, so the status must come from the return value.
		if install_omniroute; then exit 0; else exit 1; fi
	' _ "$REPO_ROOT"
	[ "$status" -ne 0 ]
}

@test "install_omniroute links the bun-global binary into ~/.local/bin so fish finds it" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		bin=$(mktemp -d)
		fakebin=$(mktemp -d)
		trap '\''rm -rf "$home" "$bin" "$fakebin"'\'' EXIT
		printf "#!/bin/sh\ncase \"\$*\" in\n\"pm bin -g\") echo \"%s\" ;;\n*) echo stub-bun ;;\nesac\n" "$fakebin" >"$bin/bun"
		chmod +x "$bin/bun"
		printf "#!/bin/sh\necho 3.8.55\n" >"$fakebin/omniroute"
		chmod +x "$fakebin/omniroute"
		export HOME="$home" DRY_RUN=false PATH="$bin:/usr/bin:/bin"
		source "$1/cli.sh"
		install_npm_tool() { echo NPM_INSTALL_ATTEMPTED; }
		install_omniroute
		[ -L "$home/.local/bin/omniroute" ]
		[ "$(readlink "$home/.local/bin/omniroute")" = "$fakebin/omniroute" ]
		command -v omniroute >/dev/null
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"NPM_INSTALL_ATTEMPTED"* ]]
}

@test "generate_omniroute_configs requires explicit opt-in and never auto-exports" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$home/.omniroute"
		printf '\''live-db-do-not-copy\n'\'' >"$home/.omniroute/storage.sqlite"
		export HOME="$home" DRY_RUN=false
		unset OMNIROUTE_EXPORT
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_omniroute_configs
		[ ! -d "$repo/configs/omniroute" ]
		[ ! -d "$home/.omniroute/backups" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"Skipping OmniRoute export"* ]]
}

# Stub `omniroute backup create --name NAME` in a fixture bin dir: writes a
# fixture snapshot under $HOME/.omniroute/backups/omniroute-backup-NAME/.
make_omniroute_stub() {
	local bin="$1"
	cat >"$bin/omniroute" <<'STUB'
#!/bin/sh
name=""
prev=""
for arg in "$@"; do
	[ "$prev" = "--name" ] && name="$arg"
	prev="$arg"
done
dir="$HOME/.omniroute/backups/omniroute-backup-$name"
mkdir -p "$dir"
printf 'backup-sqlite-fixture\n' >"$dir/storage.sqlite"
printf '{"name":"%s"}\n' "$name" >"$dir/backup-info.json"
echo "Backup saved to $dir"
STUB
	chmod +x "$bin/omniroute"
}

@test "generate_omniroute_configs exports the backup snapshot and key with 600 permissions" {
	bin=$(mktemp -d)
	make_omniroute_stub "$bin"
	export OMNIROUTE_STUB_BIN="$bin"
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$home/.omniroute"
		printf '\''live-db-do-not-copy\n'\'' >"$home/.omniroute/storage.sqlite"
		printf '\''STORAGE_ENCRYPTION_KEY=fixture-key\n'\'' >"$home/.omniroute/.env"
		export HOME="$home" DRY_RUN=false OMNIROUTE_EXPORT=1 PATH="$OMNIROUTE_STUB_BIN:$PATH"
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_omniroute_configs
		# The exported database is the backup snapshot, not the live file.
		cmp "$home/.omniroute/backups/omniroute-backup-my-ai-tools-export/storage.sqlite" \
			"$repo/configs/omniroute/storage.sqlite"
		cmp "$home/.omniroute/.env" "$repo/configs/omniroute/.env"
		[ -f "$repo/configs/omniroute/backup-info.json" ]
		! grep -R -F "live-db-do-not-copy" "$repo/configs/omniroute"
		for f in "$repo/configs/omniroute/storage.sqlite" "$repo/configs/omniroute/.env"; do
			mode=$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")
			[ "$mode" = "600" ]
		done
	' _ "$REPO_ROOT"
	rm -rf "$bin"
	[ "$status" -eq 0 ]
	[[ "$output" == *"OmniRoute configs generated"* ]]
	[[ "$output" == *"must never be committed"* ]]
}

@test "generate_omniroute_configs prunes a stale encryption key" {
	bin=$(mktemp -d)
	make_omniroute_stub "$bin"
	export OMNIROUTE_STUB_BIN="$bin"
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$home/.omniroute" "$repo/configs/omniroute"
		printf '\''STORAGE_ENCRYPTION_KEY=stale-key\n'\'' >"$repo/configs/omniroute/.env"
		export HOME="$home" DRY_RUN=false OMNIROUTE_EXPORT=1 PATH="$OMNIROUTE_STUB_BIN:$PATH"
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_omniroute_configs
		[ -f "$repo/configs/omniroute/storage.sqlite" ]
		[ ! -e "$repo/configs/omniroute/.env" ]
	' _ "$REPO_ROOT"
	rm -rf "$bin"
	[ "$status" -eq 0 ]
}

@test "generate_omniroute_configs fails soft without the omniroute binary" {
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		bin=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo" "$bin"'\'' EXIT
		mkdir -p "$home/.omniroute"
		export HOME="$home" DRY_RUN=false OMNIROUTE_EXPORT=1 PATH="$bin:/usr/bin:/bin"
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_omniroute_configs
		[ ! -d "$repo/configs/omniroute" ]
	' _ "$REPO_ROOT"
	[ "$status" -eq 0 ]
	[[ "$output" == *"OmniRoute CLI not found"* ]]
}

@test "generate_omniroute_configs creates nothing under dry-run" {
	bin=$(mktemp -d)
	make_omniroute_stub "$bin"
	export OMNIROUTE_STUB_BIN="$bin"
	run bash -c '
		set -e
		home=$(mktemp -d)
		repo=$(mktemp -d)
		trap '\''rm -rf "$home" "$repo"'\'' EXIT
		mkdir -p "$home/.omniroute"
		export HOME="$home" DRY_RUN=true OMNIROUTE_EXPORT=1 PATH="$OMNIROUTE_STUB_BIN:$PATH"
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		generate_omniroute_configs
		[ ! -d "$repo/configs/omniroute" ]
		[ ! -d "$home/.omniroute/backups" ]
	' _ "$REPO_ROOT"
	rm -rf "$bin"
	[ "$status" -eq 0 ]
}

@test "generate_omniroute_configs refuses a data directory inside the export directory" {
	bin=$(mktemp -d)
	make_omniroute_stub "$bin"
	export OMNIROUTE_STUB_BIN="$bin"
	run bash -c '
		set -e
		repo=$(mktemp -d)
		trap '\''rm -rf "$repo"'\'' EXIT
		live="$repo/configs/omniroute"
		mkdir -p "$live"
		printf '\''live\n'\'' >"$live/storage.sqlite"
		export DRY_RUN=false OMNIROUTE_EXPORT=1 PATH="$OMNIROUTE_STUB_BIN:$PATH"
		source "$1/generate.sh"
		SCRIPT_DIR="$repo"
		OMNIROUTE_DATA_DIR="$live" generate_omniroute_configs
		[ -f "$live/storage.sqlite" ]
		grep -qx '\''live'\'' "$live/storage.sqlite"
	' _ "$REPO_ROOT"
	rm -rf "$bin"
	[ "$status" -eq 0 ]
	[[ "$output" == *"must not be inside"* ]]
}

@test "the exported database and key are gitignored" {
	run git -C "$REPO_ROOT" check-ignore -q configs/omniroute/storage.sqlite
	[ "$status" -eq 0 ]
	run git -C "$REPO_ROOT" check-ignore -q configs/omniroute/.env
	[ "$status" -eq 0 ]
	run git -C "$REPO_ROOT" check-ignore -q configs/omniroute/backup-info.json
	[ "$status" -eq 0 ]
	# The policy README stays tracked.
	run git -C "$REPO_ROOT" check-ignore -q configs/omniroute/README.md
	[ "$status" -ne 0 ]
}

@test "README documents OmniRoute support" {
	run grep -F '## 🛜 OmniRoute (Optional)' "$README"
	[ "$status" -eq 0 ]
	run grep -F 'OMNIROUTE_EXPORT=1 ./generate.sh' "$README"
	[ "$status" -eq 0 ]
	run grep -F -- '--with-tools=omniroute' "$REPO_ROOT/configs/omniroute/README.md"
	[ "$status" -eq 0 ]
	run grep -F 'cannot be imported' "$REPO_ROOT/configs/omniroute/README.md"
	[ "$status" -eq 0 ]
	run grep -F 'OmniRoute' "$REPO_ROOT/README.md"
	[ "$status" -eq 0 ]
}

@test "OmniRoute support has a changeset" {
	[ -f "$REPO_ROOT/.changeset/add-omniroute-support.md" ]
}
