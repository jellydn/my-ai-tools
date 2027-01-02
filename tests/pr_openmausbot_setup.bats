#!/usr/bin/env bats

setup() {
	REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/.." && pwd)"
	SKILL="$REPO_ROOT/skills/openmausbot-setup"
	FAKE_HOME="$BATS_TEST_TMPDIR/home"
	FAKE_BIN="$BATS_TEST_TMPDIR/bin"
	BOT="$BATS_TEST_TMPDIR/bot"
	mkdir -p "$FAKE_HOME" "$FAKE_BIN" "$BOT"
	# setup.sh needs mise and just on PATH; the tests skip the installs.
	for tool in mise just; do
		printf '#!/bin/sh\nexit 0\n' >"$FAKE_BIN/$tool"
		chmod +x "$FAKE_BIN/$tool"
	done

	# A checkout whose pnpm-workspace.yaml has the pre-patch lines at the hunk
	# positions, so the shipped patch applies as it does at the pinned commit.
	awk '
		/^@@/ { split($2, r, ","); start = substr(r[1], 2); while (n < start - 1) { print "# filler " n; n++ }; inhunk = 1; next }
		inhunk && /^[ -]/ { print substr($0, 2); n++ }
	' "$SKILL/files/pnpm-workspace.patch" >"$BOT/pnpm-workspace.yaml"
	git -C "$BOT" init -q
	git -C "$BOT" add pnpm-workspace.yaml
	git -C "$BOT" -c user.name=t -c user.email=t@t commit -qm base
	COMMIT="$(git -C "$BOT" rev-parse HEAD)"
}

run_setup() {
	run env HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
		bash "$SKILL/scripts/setup.sh" --dir "$BOT" --commit "$COMMIT" --skip-install "$@"
}

@test "setup applies the patch once, hides its own files, and writes .env.local" {
	run_setup --server-port 18799 --public-url https://bot.example.com/ --tunnel bot2
	[ "$status" -eq 0 ]
	grep -qxF '  workerd: true' "$BOT/pnpm-workspace.yaml"
	[ "$(git -C "$BOT" status --porcelain)" = " M pnpm-workspace.yaml" ]
	[ -f "$BOT/justfile" ] && [ -f "$BOT/docs/local-vm-runtimes.md" ]
	grep -qxF 'node = "26.15.1"' "$BOT/mise.toml"
	[ "$(grep -E '^OMB_' "$BOT/.env.local")" = "$(printf '%s\n' \
		OMB_PORT=18799 OMB_UI_PORT=5199 OMB_PUBLIC_URL=https://bot.example.com OMB_TUNNEL_NAME=bot2)" ]

	run_setup
	[ "$status" -eq 0 ]
	[[ "$output" == *"patch is already applied"* ]]
}

@test "a second run changes only the .env.local keys it is given" {
	run_setup --server-port 18799 --tunnel bot2
	[ "$status" -eq 0 ]
	printf 'OMB_LICENSE_KEY=kept\n' >>"$BOT/.env.local"

	run_setup --app-port 15199 --public-url https://bot3.example.com
	[ "$status" -eq 0 ]
	[ "$(grep -E '^OMB_' "$BOT/.env.local")" = "$(printf '%s\n' \
		OMB_PORT=18799 OMB_UI_PORT=15199 OMB_PUBLIC_URL=https://bot3.example.com OMB_TUNNEL_NAME=bot2 \
		OMB_LICENSE_KEY=kept)" ]
}

@test "launchd plists escape XML characters in the label and paths" {
	cat >"$FAKE_BIN/plutil" <<'EOF'
#!/bin/sh
# Stands in for macOS plutil -lint -s: fail unless the plist parses.
exec python3 -c 'import plistlib, sys; plistlib.load(open(sys.argv[-1], "rb"))' "$@"
EOF
	chmod +x "$FAKE_BIN/plutil"
	local dir="$BATS_TEST_TMPDIR/bot & <x>" home="$BATS_TEST_TMPDIR/home & <y>"
	mkdir -p "$home"

	run env HOME="$home" PATH="$FAKE_BIN:/usr/bin:/bin" bash "$SKILL/scripts/setup.sh" --dir "$dir" \
		--repo "$BOT" --commit "$COMMIT" --skip-install --launchd --no-load --label-prefix 'dev.a&b<c>'
	[ "$status" -eq 0 ]
	run python3 -c 'import plistlib, sys
p = plistlib.load(open(sys.argv[1], "rb"))
print(p["Label"], p["WorkingDirectory"], p["ProgramArguments"][2], p["EnvironmentVariables"]["HOME"], sep="\n")' \
		"$dir/.just/launchd/dev.a&b<c>.server.plist"
	[ "$status" -eq 0 ]
	[ "$output" = "$(printf '%s\n' 'dev.a&b<c>.server' "$dir" "$dir/justfile" "$home")" ]
}

@test "setup accepts a short SHA of its checkout and refuses another commit" {
	run_setup
	[ "$status" -eq 0 ]
	run env HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
		bash "$SKILL/scripts/setup.sh" --dir "$BOT" --commit "${COMMIT:0:7}" --skip-install
	[ "$status" -eq 0 ]
	run env HOME="$FAKE_HOME" PATH="$FAKE_BIN:/usr/bin:/bin" \
		bash "$SKILL/scripts/setup.sh" --dir "$BOT" --commit 0000000 --skip-install
	[ "$status" -ne 0 ]
	[[ "$output" == *"not 0000000"* ]]
}
