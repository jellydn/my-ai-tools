#!/usr/bin/env bats
# Install into a throwaway HOME and compare the file tree (paths + exec bits) to a snapshot.
# Refresh after an intended change: UPDATE_SNAPSHOT=1 bats tests/pr_install_snapshot.bats

load helpers

SNAPSHOT="$REPO_ROOT/tests/fixtures/install-tree.txt"

setup() {
    TEST_HOME="$(mktemp -d)"
    # Fixed tool set so the tree does not depend on which agent CLIs the host has installed.
    SHIM_BIN="$(mktemp -d)"
    local c p
    for c in bash sh env jq python3 git cat cp mv rm mkdir chmod ln ls find sed awk grep sort head tail tr cut wc \
        uname dirname basename date mktemp readlink touch diff cmp xargs tee stat id sleep sha256sum uniq rmdir; do
        p="$(command -v "$c")" && ln -s "$p" "$SHIM_BIN/$c"
    done
}

teardown() {
    rm -rf "$TEST_HOME" "$SHIM_BIN"
}

run_clean() { # run_clean <command> - runs with an empty environment, the shim PATH, and TEST_HOME
    env -i HOME="$TEST_HOME" PATH="$SHIM_BIN" bash -c "cd '$REPO_ROOT' && $1" </dev/null
}

file_tree() {
    (cd "$TEST_HOME" && find . \( -type f -o -type l \) | LC_ALL=C sort | while read -r f; do
        if [ -x "$f" ]; then echo "x $f"; else echo "- $f"; fi
    done)
}

@test "copy_configurations writes the snapshot file tree" {
    mkdir -p "$TEST_HOME/.cursor" "$TEST_HOME/.config/opencode" "$TEST_HOME/.codex"
    run run_clean 'export DRY_RUN=false YES_TO_ALL=false; source ./cli.sh; copy_configurations'
    [ "$status" -eq 0 ]

    if [ "${UPDATE_SNAPSHOT:-}" = 1 ]; then
        file_tree >"$SNAPSHOT"
    fi
    run diff -u "$SNAPSHOT" <(file_tree)
    if [ "$status" -ne 0 ]; then
        echo "$output"
        echo "Install tree changed. If intended, run: UPDATE_SNAPSHOT=1 bats tests/pr_install_snapshot.bats"
        return 1
    fi
}

@test "cli.sh --dry-run --yes --with-tools=cline leaves HOME unchanged" {
    # Existing installed files must survive a dry run, not only "no new files" (a dry-run rm -rf once deleted these).
    mkdir -p "$TEST_HOME/.cline/skills/code-reviewer"
    echo keep >"$TEST_HOME/.cline/skills/code-reviewer/SKILL.md"
    local before
    before="$(file_tree)"
    # Stubs instead of the host PATH: real agent CLIs write their own caches into HOME
    # even for --version. Node and npm get past the prerequisite checks; claude enables
    # the plugin marketplace path and, like the real CLI, writes when it adds one.
    printf '#!/bin/sh\necho v24.0.0\n' >"$SHIM_BIN/node"
    printf '#!/bin/sh\necho 11.0.0\n' >"$SHIM_BIN/npm"
    printf '#!/bin/sh\ncase "$*" in "plugin marketplace add"*) mkdir -p "$HOME/.claude/plugins" && touch "$HOME/.claude/plugins/known_marketplaces.json" ;; esac\necho 2.0.0\n' >"$SHIM_BIN/claude"
    chmod +x "$SHIM_BIN/node" "$SHIM_BIN/npm" "$SHIM_BIN/claude"
    HOME="$TEST_HOME" PATH="$SHIM_BIN" run "$REPO_ROOT/cli.sh" --dry-run --yes --with-tools=cline </dev/null
    [ "$status" -eq 0 ]
    [ "$(file_tree)" = "$before" ]
    # file_tree lists files only; plugin preparation used to create this empty directory.
    [ ! -e "$TEST_HOME/.claude" ]
}
