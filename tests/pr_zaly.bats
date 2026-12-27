#!/usr/bin/env bats
# Tests for configs/zaly/ and the Zaly install and export paths

load helpers

ZALY_CONFIG="$REPO_ROOT/configs/zaly/config.json"

run_copy_zaly_configs() {
	env HOME="$1" REPO_ROOT="$REPO_ROOT" DRY_RUN="${2:-false}" bash -c '
		export DRY_RUN YES_TO_ALL=false VERBOSE=false
		source "$REPO_ROOT/cli.sh"
		copy_zaly_configs
	'
}

@test "configs/zaly/config.json defines every shared registry MCP server as stdio" {
	require_jq
	run jq -n -e --slurpfile zaly "$ZALY_CONFIG" --slurpfile registry "$REPO_ROOT/configs/mcp-registry.json" '
		($registry[0].mcpServers | keys) == ($zaly[0].mcp | keys)
		and all($zaly[0].mcp[]; .type == "stdio")
		and all($registry[0].mcpServers | to_entries[];
			$zaly[0].mcp[.key].command == .value.command and $zaly[0].mcp[.key].args == .value.args)
	'
	[ "$status" -eq 0 ]
}

@test "copy_zaly_configs installs config.json, AGENTS.md, and commands on a fresh machine" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-fresh-home"
	mkdir -p "$test_home/.config/zaly"

	run run_copy_zaly_configs "$test_home"

	[ "$status" -eq 0 ]
	cmp -s "$ZALY_CONFIG" "$test_home/.config/zaly/config.json"
	cmp -s "$REPO_ROOT/configs/zaly/AGENTS.md" "$test_home/.config/zaly/AGENTS.md"
	diff -r "$REPO_ROOT/configs/zaly/commands" "$test_home/.config/zaly/commands"
}

@test "copy_zaly_configs keeps user settings, MCP servers, and commands in an existing setup" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-existing-home"
	mkdir -p "$test_home/.config/zaly/commands"
	printf '# my command\n' >"$test_home/.config/zaly/commands/mine.md"
	printf '# my reviewer\n' >"$test_home/.config/zaly/commands/code-reviewer.md"
	cat >"$test_home/.config/zaly/config.json" <<'JSON'
{
	"trust": "always",
	"model": "anthropic/claude-sonnet",
	"mcp": {
		"qmd": { "type": "stdio", "command": "my-qmd", "args": [] },
		"linear": { "type": "http", "url": "https://mcp.linear.app/mcp" }
	}
}
JSON

	run run_copy_zaly_configs "$test_home"

	[ "$status" -eq 0 ]
	run jq -e '
		.trust == "always"
		and .model == "anthropic/claude-sonnet"
		and .mcp.qmd.command == "my-qmd"
		and .mcp.linear.url == "https://mcp.linear.app/mcp"
		and .mcp.context7.command == "npx"
		and .mcp.sem.command == "sem-mcp"
	' "$test_home/.config/zaly/config.json"
	[ "$status" -eq 0 ]
	[ "$(cat "$test_home/.config/zaly/commands/mine.md")" = "# my command" ]
	cmp -s "$REPO_ROOT/configs/zaly/commands/code-reviewer.md" "$test_home/.config/zaly/commands/code-reviewer.md"
	[ "$(cat "$test_home/.config/zaly/commands/code-reviewer.md.bak")" = "# my reviewer" ]

	# A rerun must not replace the user's backup with the bundled copy.
	run run_copy_zaly_configs "$test_home"
	[ "$status" -eq 0 ]
	[ "$(cat "$test_home/.config/zaly/commands/code-reviewer.md.bak")" = "# my reviewer" ]
}

@test "copy_zaly_configs dry run leaves an existing config.json untouched" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-dry-run-home"
	mkdir -p "$test_home/.config/zaly"
	printf '{"trust":"always","mcp":{}}\n' >"$test_home/.config/zaly/config.json"
	cp "$test_home/.config/zaly/config.json" "$BATS_TEST_TMPDIR/zaly-dry-run-before.json"

	run run_copy_zaly_configs "$test_home" true

	[ "$status" -eq 0 ]
	[[ "$output" == *"Would add shared MCP servers"* ]] || false
	cmp -s "$BATS_TEST_TMPDIR/zaly-dry-run-before.json" "$test_home/.config/zaly/config.json"
	run ls -A "$test_home/.config/zaly"
	[ "$output" = "config.json" ]
}

@test "copy_zaly_configs leaves an existing config.json unchanged unless it is one JSON object" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-invalid-home"
	mkdir -p "$test_home/.config/zaly"
	local input
	for input in '{ not json' '{} {}' '[]' 'null' '  '; do
		printf '%s\n' "$input" >"$test_home/.config/zaly/config.json"

		run run_copy_zaly_configs "$test_home"

		[ "$status" -eq 0 ]
		[[ "$output" == *"left it unchanged"* ]] || false
		[ "$(cat "$test_home/.config/zaly/config.json")" = "$input" ]
		run find "$test_home/.config/zaly" -name '.config.json.my-ai-tools.*'
		[ -z "$output" ]
	done
}

@test "generate_zaly_configs exports only the MCP servers, and the commands" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-generate-home"
	local output_repo="$BATS_TEST_TMPDIR/zaly-output-repo"
	mkdir -p "$test_home/.config/zaly/commands" "$output_repo"
	printf '# my command\n' >"$test_home/.config/zaly/commands/mine.md"
	cat >"$test_home/.config/zaly/config.json" <<'JSON'
{
	"trust": "always",
	"resources": { "/Users/me/project/.zaly": { "enabled": true } },
	"mcp": { "qmd": { "type": "stdio", "command": "qmd", "args": ["mcp"] } }
}
JSON

	run env HOME="$test_home" REPO_ROOT="$REPO_ROOT" OUTPUT_REPO="$output_repo" bash -c '
		export DRY_RUN=false VERBOSE=false
		source "$REPO_ROOT/generate.sh"
		SCRIPT_DIR="$OUTPUT_REPO"
		generate_zaly_configs
	'

	[ "$status" -eq 0 ]
	run jq -c 'del(."$schema")' "$output_repo/configs/zaly/config.json"
	[ "$output" = '{"mcp":{"qmd":{"type":"stdio","command":"qmd","args":["mcp"]}}}' ]
	[ "$(cat "$output_repo/configs/zaly/commands/mine.md")" = "# my command" ]
}

@test "generate_zaly_configs keeps the repo config unless the Zaly config is one JSON object" {
	require_jq
	local test_home="$BATS_TEST_TMPDIR/zaly-bad-home"
	local output_repo="$BATS_TEST_TMPDIR/zaly-bad-repo"
	mkdir -p "$test_home/.config/zaly" "$output_repo/configs/zaly"
	local input
	for input in '  ' '{} {}' '[]' 'null'; do
		printf '%s\n' "$input" >"$test_home/.config/zaly/config.json"
		printf '{"mcp":{"keep":{}}}\n' >"$output_repo/configs/zaly/config.json"

		run env HOME="$test_home" REPO_ROOT="$REPO_ROOT" OUTPUT_REPO="$output_repo" bash -c '
			export DRY_RUN=false VERBOSE=false
			source "$REPO_ROOT/generate.sh"
			SCRIPT_DIR="$OUTPUT_REPO"
			generate_zaly_configs
		'

		[ "$status" -eq 0 ]
		[[ "$output" != *"Zaly MCP servers exported"* ]] || false
		[ "$(cat "$output_repo/configs/zaly/config.json")" = '{"mcp":{"keep":{}}}' ]
	done
}

@test "generate_zaly_configs round-trips the repo config.json in Biome format" {
	require_jq
	[ -x "$REPO_ROOT/node_modules/.bin/biome" ] || skip "biome not installed"
	local test_home="$BATS_TEST_TMPDIR/zaly-roundtrip-home"
	local output_repo="$BATS_TEST_TMPDIR/zaly-roundtrip-repo"
	mkdir -p "$test_home/.config/zaly" "$output_repo"
	jq '. + {trust: "always"}' "$ZALY_CONFIG" >"$test_home/.config/zaly/config.json"
	cp "$REPO_ROOT/biome.json" "$REPO_ROOT/.gitignore" "$output_repo/"
	ln -s "$REPO_ROOT/node_modules" "$output_repo/node_modules"

	run env HOME="$test_home" REPO_ROOT="$REPO_ROOT" OUTPUT_REPO="$output_repo" bash -c '
		export DRY_RUN=false VERBOSE=false
		source "$REPO_ROOT/generate.sh"
		SCRIPT_DIR="$OUTPUT_REPO"
		generate_zaly_configs
	'

	[ "$status" -eq 0 ]
	diff "$ZALY_CONFIG" "$output_repo/configs/zaly/config.json"
}
