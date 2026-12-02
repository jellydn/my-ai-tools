---
title: "Verification — [Feature Name] — YYYY-MM-DD"
type: verification
requirements: [REQ-DOMAIN-NNN]
sources: [path/to/implementation.ts, path/to/implementation.test.ts]
depends_on: [path/to/imported-module.ts, path/to/shared-middleware.ts] # [] if none
checked_at: [short-sha]
verified_at: [clean commit of this run, or empty for a dirty run]
updated: YYYY-MM-DD
---

# Verification — [Feature Name]

Feature: [[Feature Name]] · Commit: [short-sha] · Tree: clean / dirty (base [short-sha]) · Date: YYYY-MM-DD

## Summary

[N] of [M] requirements Met. [N] Not met. [N] Unverified.

## Acceptance scenarios

<!-- Derived from the requirement text before reading the existing tests. -->

| Requirement    | Approved | Derived scenario                                         |
| -------------- | -------- | -------------------------------------------------------- |
| REQ-DOMAIN-NNN | yes / no | [main path, authorization, boundary, error, concurrency] |

## Test runs

| Command          | Commit      | Tree                    | Result                          | Notes                  |
| ---------------- | ----------- | ----------------------- | ------------------------------- | ---------------------- |
| `[test command]` | [short-sha] | clean / dirty ([files]) | [N passed, N failed, N skipped] | [local or CI run link] |

Untracked files ignored: [paths outside the evidence set and test paths, e.g. `.planning/`, or "none"]

<!-- If tests could not run, say why here. Affected requirements stay Unverified, unless the implementation contradicts them; those stay Not met. A dirty run is provisional: no scenario becomes Passed or Failed. -->

## Requirement matrix

| Requirement    | Expected            | Implementation evidence                       | Test evidence        | Verdict    |
| -------------- | ------------------- | --------------------------------------------- | -------------------- | ---------- |
| REQ-DOMAIN-NNN | [Expected behavior] | `path:line` — Observed                        | [file › test] Passed | Met        |
| REQ-DOMAIN-NNN | [Expected behavior] | `path:line` — Observed                        | none                 | Unverified |
| REQ-DOMAIN-NNN | [Expected behavior] | `path:line` contradicts: [what the code does] | [file › test] Failed | Not met    |

Verdicts:

- **Met**: the requirement is approved, the implementation matches, it has at least one derived scenario, and every derived scenario Passed in a clean run at this commit.
- **Not met**: the implementation contradicts the requirement, or a test run on a clean tree does. A failing test from a dirty tree alone does not make it Not met.
- **Unverified**: nothing contradicts the requirement, but it is a draft, it has no scenario, at least one scenario is Untested, or the run was on a dirty tree.

## Scenarios

| Scenario   | Requirement    | Test                       | Status                     |
| ---------- | -------------- | -------------------------- | -------------------------- |
| [Scenario] | REQ-DOMAIN-NNN | [file › test name or none] | Passed / Failed / Untested |

## Gaps

- **Missing tests:** [derived scenarios with no matching test, e.g., concurrency, authorization, error paths]
- **Tests with no scenario:** [passing tests that match no derived scenario; not counted as coverage]
- **Mismatches:** [requirement vs implementation contradictions for human decision]
- **Unapproved requirements:** [draft REQ IDs]

## Risks for human review

- [Risk] — [State] ([evidence])
