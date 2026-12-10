#!/usr/bin/env bats
# Tests for scripts/check-conventions.sh

load helpers

CHECK="$REPO_ROOT/scripts/check-conventions.sh"

setup() {
    FIXTURE="$(mktemp -d)"
    mkdir -p "$FIXTURE/lib" "$FIXTURE/configs/tool"
    printf '#!/bin/bash\n' >"$FIXTURE/lib/common.sh"
    printf '#!/bin/bash\n' >"$FIXTURE/lib/require_bash.sh"
}

teardown() {
    rm -rf "$FIXTURE"
}

@test "repository passes its own shell conventions" {
    run "$CHECK"
    [ "$status" -eq 0 ]
}

@test "allowed forms pass: guarded entry point, temp cleanup, comments, markers" {
    cat >"$FIXTURE/cli.sh" <<'EOF'
#!/bin/bash
# Example: /Users/alice/project in a comment is fine
. "$(dirname "$0")/lib/require_bash.sh"
set -e
source "$(dirname "$0")/lib/common.sh"
tmp_file=$(mktemp)
rm -f "$tmp_file"
execute_quoted rm -rf "$HOME/.tool/skills"
dir="$HOME/bin"
export PATH="$dir:$PATH" # conventions-ok: test helper
EOF
    printf '{"path": "$HOME/.tool"}\n' >"$FIXTURE/configs/tool/settings.json"
    run "$CHECK" "$FIXTURE"
    [ "$status" -eq 0 ]
}

@test "flags each violated rule" {
    cat >"$FIXTURE/cli.sh" <<'EOF'
#!/bin/bash
set -e
source "$(dirname "$0")/lib/common.sh"
. "$(dirname "$0")/lib/require_bash.sh"
EOF
    printf 'export PATH="/opt/bin:$PATH"\nrm -rf "$cache_dir"\ncp a "$HOME/.tool/a"\n' >"$FIXTURE/lib/install.sh"
    printf '{"path": "/home/alice/.tool"}\n' >"$FIXTURE/configs/tool/settings.json"
    run "$CHECK" "$FIXTURE"
    [ "$status" -eq 1 ]
    [[ "$output" == *"lib/install.sh:1:"* ]]
    [[ "$output" == *"configs/tool/settings.json:1:"* ]]
    [[ "$output" == *"lib/install.sh:2:"* ]]
    [[ "$output" == *"lib/install.sh:3:"* ]]
    [[ "$output" == *"Source lib/require_bash.sh before set -e and lib/common.sh"$'\n'"cli.sh"* ]]
}

@test "flags bash syntax errors and shellcheck warnings" {
    printf 'if true; then\n' >"$FIXTURE/lib/broken.sh"
    mkdir -p "$FIXTURE/configs/tool/hooks" "$FIXTURE/configs/tool/node_modules"
    printf '#!/bin/bash\necho "$undefined_var"\n' >"$FIXTURE/configs/tool/hooks/warn.sh"
    printf 'if true; then\n' >"$FIXTURE/configs/tool/node_modules/vendored.sh"
    run "$CHECK" "$FIXTURE"
    [ "$status" -eq 1 ]
    [[ "$output" == *"bash -n syntax error"$'\n'"lib/broken.sh"* ]]
    [[ "$output" == *"configs/tool/hooks/warn.sh:2:"*"SC2154"* ]]
    [[ "$output" != *"vendored.sh"* ]]
}

@test "flags set -e placed before the re-exec guard" {
    cat >"$FIXTURE/generate.sh" <<'EOF'
#!/bin/bash
set -e
. "$(dirname "$0")/lib/require_bash.sh"
source "$(dirname "$0")/lib/common.sh"
EOF
    run "$CHECK" "$FIXTURE"
    [ "$status" -eq 1 ]
    [[ "$output" == *"generate.sh"* ]]
}
