#!/usr/bin/env bats
# Test suite for configs/recommend-skills.json and related tool-reference content

REPO_ROOT="$BATS_TEST_DIRNAME/.."
RECOMMEND_SKILLS_JSON="$REPO_ROOT/configs/recommend-skills.json"
README_FILE="$REPO_ROOT/TOOL_REFERENCE.md"

# ---------------------------------------------------------------------------
# configs/recommend-skills.json – structural / schema tests
# ---------------------------------------------------------------------------

@test "recommend-skills.json is valid JSON" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq empty "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
}

@test "recommend-skills.json has top-level recommended_skills array" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '.recommended_skills | type == "array"' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "recommend-skills.json has at least 10 entries in recommended_skills" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '.recommended_skills | length' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" -ge 10 ]
}

@test "every entry in recommended-skills.json has a non-empty repo field" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == null or .repo == "")] | length == 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "every entry in recommended-skills.json has a non-empty description field" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.description == null or .description == "")] | length == 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

# ---------------------------------------------------------------------------
# grill-with-docs entry (renamed from grill-me)
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains grill-with-docs skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.skill == "grill-with-docs")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "grill-with-docs entry has correct repo mattpocock/skills" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "grill-with-docs")][0].repo' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "mattpocock/skills" ]
}

@test "grill-with-docs entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "grill-with-docs")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "grill-with-docs description mentions docs-grounded or stress-test" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "grill-with-docs")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"docs"* ]] || [[ "$output" == *"stress"* ]]
}

# ---------------------------------------------------------------------------
# improve-codebase-architecture entry (newly added)
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains improve-codebase-architecture skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.skill == "improve-codebase-architecture")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "improve-codebase-architecture entry has correct repo mattpocock/skills" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '.recommended_skills[] | select(.skill == "improve-codebase-architecture") | .repo' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "mattpocock/skills" ]
}

@test "improve-codebase-architecture entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "improve-codebase-architecture")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "improve-codebase-architecture description mentions codebase or architecture" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "improve-codebase-architecture")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"codebase"* ]] || [[ "$output" == *"architecture"* ]]
}

# ---------------------------------------------------------------------------
# Regression: old grill-me skill must no longer be present
# ---------------------------------------------------------------------------

@test "recommend-skills.json does not contain the old grill-me skill" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.skill == "grill-me")] | length == 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

# ---------------------------------------------------------------------------
# Both mattpocock entries exist and share the same repo
# ---------------------------------------------------------------------------

@test "recommend-skills.json has at least two mattpocock/skills entries" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "mattpocock/skills")] | length' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" -ge 2 ]
}

@test "all mattpocock/skills entries have a skill field specified" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "mattpocock/skills") | select(.skill == null or .skill == "")] | length == 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

# ---------------------------------------------------------------------------
# README.md – install command content tests
# ---------------------------------------------------------------------------

@test "README.md install block contains grill-with-docs install command" {
    run grep -F 'npx skills add mattpocock/skills --skill grill-with-docs' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md install block contains improve-codebase-architecture install command" {
    run grep -F 'npx skills add mattpocock/skills --skill improve-codebase-architecture' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md does not have old bare grill-me install command" {
    # The old line was: npx skills add mattpocock/skills --skill grill-me
    # After the PR the skill was renamed, so the bare 'grill-me' argument must be absent
    run grep -F 'mattpocock/skills --skill grill-me' "$README_FILE"
    # grep should find the lines – verify they only reference the new skill names
    if [ "$status" -eq 0 ]; then
        # output must not contain a line ending exactly in 'grill-me' (not grill-with-docs)
        echo "$output" | grep -qP '\bgrill-me\b(?!-)' && return 1 || return 0
    fi
    return 0
}

@test "README.md Matt Pocock table row references grill-with-docs" {
    run grep -F 'grill-with-docs' "$README_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"mattpocock"* ]]
}

@test "README.md Matt Pocock table row references improve-codebase-architecture" {
    run grep -F 'improve-codebase-architecture' "$README_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"mattpocock"* ]]
}

@test "README.md install commands include both new mattpocock skills on separate lines" {
    run grep -c 'npx skills add mattpocock/skills --skill' "$README_FILE"
    [ "$status" -eq 0 ]
    [ "$output" -ge 2 ]
}

@test "README.md install block contains no-use-effect install command" {
    run grep -F 'npx skills add factory-ai/factory-plugins --skill no-use-effect' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md install block contains modern-web-guidance install command" {
    run grep -F 'npx skills add GoogleChrome/modern-web-guidance --skill modern-web-guidance' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md table row references GoogleChrome/modern-web-guidance" {
    run grep -F 'GoogleChrome/modern-web-guidance' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md install block contains mac-ocr install command" {
    run grep -F 'npx skills add privatenumber/mac-ocr --skill mac-ocr' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md table row references privatenumber/mac-ocr" {
    run grep -F '[privatenumber/mac-ocr]' "$README_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"mac-ocr"* ]]
}

@test "recommend-skills.json contains openclaw autoreview skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "openclaw/agent-skills" and .skill == "autoreview")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "README.md install block contains openclaw autoreview install command" {
    run grep -F 'npx skills add openclaw/agent-skills --skill autoreview' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md table row references openclaw autoreview SKILL.md URL" {
    run grep -F 'https://github.com/openclaw/agent-skills/blob/main/skills/autoreview/SKILL.md' "$README_FILE"
    [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# modem-dev/hunk hunk-review entry (newly added)
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains modem-dev/hunk hunk-review skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "modem-dev/hunk" and .skill == "hunk-review")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "hunk-review entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "hunk-review")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "hunk-review description mentions diff or review" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "hunk-review")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"diff"* ]] || [[ "$output" == *"review"* ]]
}

@test "README.md install block contains modem-dev/hunk hunk-review install command" {
    run grep -F 'npx skills add modem-dev/hunk --skill hunk-review' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md table row references modem-dev/hunk hunk-review SKILL.md URL" {
    run grep -F 'https://github.com/modem-dev/hunk/blob/main/packages/hunk/skills/hunk-review/SKILL.md' "$README_FILE"
    [ "$status" -eq 0 ]
}


# ---------------------------------------------------------------------------
# shadcn/improve entry (newly added)
# ---------------------------------------------------------------------------

@test "shadcn/improve entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "shadcn/improve")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "shadcn/improve description mentions audit or plan" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "shadcn/improve")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"audit"* ]] || [[ "$output" == *"plan"* ]]
}

@test "README.md install block contains shadcn/improve install command" {
    run grep -F 'npx skills add shadcn/improve' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md table row references shadcn/improve GitHub URL" {
    run grep -F 'https://github.com/shadcn/improve' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "pstack remains the first recommendation after upstream refresh" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '.recommended_skills[0].repo' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "michael-denyer/pstack-claude" ]
}

@test "shadcn/improve entry has no skill subfield" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    # shadcn/improve is a repo-level skill, not a sub-skill – skill key must be absent
    run jq -r '[.recommended_skills[] | select(.repo == "shadcn/improve")][0].skill' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "null" ]
}

@test "shadcn/improve description mentions model cost or execution strategy" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "shadcn/improve")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"model"* ]] || [[ "$output" == *"execution"* ]]
}

@test "recommend-skills.json contains shadcn/improve at least once" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "shadcn/improve")] | length' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" -ge 1 ]
}

@test "recommend-skills.json still contains mvanhorn/last30days-skill after reorder" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "mvanhorn/last30days-skill")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "README.md Improve table row includes description about cheaper models" {
    run grep -F 'shadcn/improve' "$README_FILE"
    [ "$status" -eq 0 ]
    # The table row should contain context about planning/execution model split
    [[ "$output" == *"cheaper"* ]] || [[ "$output" == *"model"* ]] || [[ "$output" == *"plan"* ]]
}

@test "recommend-skills.json contains Gentleman-Programming/engram at least once" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "Gentleman-Programming/engram")] | length' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" -ge 1 ]
}

@test "Engram documentation describes hooks and optional network sync" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '.recommended_skills[] | select(.repo == "Gentleman-Programming/engram") | .description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"lifecycle hooks"* ]]
    [[ "$output" == *"22 MCP tools at the checked revision"* ]]
    [[ "$output" == *"optional Git/cloud sync"* ]]
    run grep -F '22 MCP tools at the checked revision' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "recommend-skills.json contains privatenumber/mac-ocr skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "privatenumber/mac-ocr" and .skill == "mac-ocr")] | length > 0' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "recommend-skills.json contains tt-a1i/archify skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "tt-a1i/archify" and .skill == "archify")] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "archify entry describes interactive system maps" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.skill == "archify")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"interactive system map"* ]]
}

@test "README.md documents Archify and its install command" {
    run grep -F 'https://github.com/tt-a1i/archify' "$README_FILE"
    [ "$status" -eq 0 ]

    run grep -F 'npx skills add tt-a1i/archify --skill archify --global --agent claude-code' "$README_FILE"
    [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# BuilderIO/skills visual-recap entry (newly added)
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains BuilderIO visual-recap skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "BuilderIO/skills" and .skill == "visual-recap")] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "BuilderIO visual-recap entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "BuilderIO/skills" and .skill == "visual-recap")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "README.md documents BuilderIO visual-recap install command" {
    run grep -F 'npx skills add BuilderIO/skills --skill visual-recap --global --agent claude-code' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md visual-recap table row references BuilderIO skills" {
    run grep -F 'https://github.com/BuilderIO/skills' "$README_FILE"
    [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# dzhng/jevgrep entry
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains dzhng/jevgrep skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "dzhng/jevgrep" and .skill == "jevgrep")] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "jevgrep entry describes behavior-based code discovery" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "dzhng/jevgrep" and .skill == "jevgrep")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"asking what code does"* ]]
}

@test "README.md documents jevgrep and its install command" {
    run grep -F 'https://github.com/dzhng/jevgrep' "$README_FILE"
    [ "$status" -eq 0 ]

    run grep -F 'npx skills add dzhng/jevgrep --skill jevgrep --global --agent claude-code' "$README_FILE"
    [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# michael-denyer/pstack-claude entry
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains pstack poteto-mode skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "michael-denyer/pstack-claude" and .skill == "poteto-mode")] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "pstack poteto-mode entry has non-empty description" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "michael-denyer/pstack-claude" and .skill == "poteto-mode")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ -n "$output" ]
}

@test "README.md documents pstack poteto-mode install command" {
    run grep -F 'npx skills add michael-denyer/pstack-claude --skill poteto-mode --global --agent claude-code' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md pstack table row references michael-denyer/pstack-claude" {
    run grep -F 'https://github.com/michael-denyer/pstack-claude' "$README_FILE"
    [ "$status" -eq 0 ]
}

# ---------------------------------------------------------------------------
# unclebob/ub-mode entry (newly added)
# ---------------------------------------------------------------------------

@test "recommend-skills.json contains unclebob ub-mode skill entry" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "unclebob/ub-mode" and .skill == "ub-mode")] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "ub-mode entry has non-empty description mentioning quality gates" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -r '[.recommended_skills[] | select(.repo == "unclebob/ub-mode" and .skill == "ub-mode")][0].description' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [[ "$output" == *"quality gates"* ]]
}

@test "README.md documents ub-mode install command" {
    run grep -F 'npx skills add unclebob/ub-mode --skill ub-mode --global --agent claude-code' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "README.md ub-mode table row references unclebob/ub-mode" {
    run grep -F 'https://github.com/unclebob/ub-mode' "$README_FILE"
    [ "$status" -eq 0 ]
}

@test "ericelliott/write-like-me is marked reference-only in the recommendation catalog" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    run jq -e '[.recommended_skills[] | select(.repo == "ericelliott/write-like-me" and .skill == "writing-like-eric-elliott" and .reference_only == true)] | length == 1' "$RECOMMEND_SKILLS_JSON"
    [ "$status" -eq 0 ]
    [ "$output" = "true" ]
}

@test "reference-only recommendations are skipped by the installer" {
    run bash -c '
        source "$1/cli.sh"
        SCRIPT_DIR="$1"
        YES_TO_ALL=false
        log_info() { printf "%s\\n" "$*"; }
        log_success() { :; }
        _detect_script_runner() { printf npx; }
        install_single_recommended_skill() { echo "unexpected installer call"; return 1; }
        jq() {
            case "$*" in
                *".recommended_skills | length"*) printf "1\\n" ;;
                *) printf "ericelliott/write-like-me\\tWriting guide\\twriting-like-eric-elliott\\ttrue\\n" ;;
            esac
        }
        install_recommended_skills
    ' _ "$REPO_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"reference only; upstream does not expose an installable SKILL.md"* ]]
    [[ "$output" != *"unexpected installer call"* ]]
}

@test "TOOL_REFERENCE documents write-like-me as reference-only without a broken install command" {
    run grep -F 'https://github.com/ericelliott/write-like-me' "$README_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"reference only"* ]]
    run grep -F 'npx skills add ericelliott/write-like-me' "$README_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"currently reports `No skills found`"* ]]
}

@test "write-like-me upstream review explains why it is not installed" {
    run grep -F 'npx skills add ericelliott/write-like-me --list' "$REPO_ROOT/docs/skill-upstreams.md"
    [ "$status" -eq 0 ]
    run grep -F 'no repository license' "$REPO_ROOT/docs/skill-upstreams.md"
    [ "$status" -eq 0 ]
}
