---
title: "[Feature Name]"
type: feature
status: active
requirements: [REQ-DOMAIN-NNN]
sources: [path/to/implementation.ts, path/to/implementation.test.ts]
depends_on: [path/to/imported-module.ts, path/to/shared-middleware.ts, migrations/, package-lock.json]
checked_at: [short-sha] # claims last read against the code
verified_at: [short-sha or empty] # clean commit of the last test run; never moved without a new run
updated: YYYY-MM-DD
---

# [Feature Name]

[One sentence: what the user can do and why it matters.]

## Expected behavior

<!-- From approved requirements only. Cite a REQ ID for each item. Do not edit to match code. -->

- [Behavior] (REQ-DOMAIN-NNN)

## Actual implementation

<!-- What the code does. Each claim ends with a state and evidence. -->

- [Claim] — Observed (`path/to/file.ts:LINE`)
- [Claim] — Verified (`test file` › "test name", `test command`, test-commit-sha)

## Business requirements

<!-- A requirement with Approved: no is never Met. -->

| ID             | Summary   | Approved | Verdict                    |
| -------------- | --------- | -------- | -------------------------- |
| REQ-DOMAIN-NNN | [Summary] | yes / no | Met / Not met / Unverified |

## Verification scenarios

<!-- Scenarios come from the requirement text, written before reading the tests. Status is current only when Last run is clean and not Stale. Keep Last run when Status goes back to Untested. -->

| Scenario                      | Requirement    | Test                       | Status                     | Last run                           |
| ----------------------------- | -------------- | -------------------------- | -------------------------- | ---------------------------------- |
| [Happy path]                  | REQ-DOMAIN-NNN | [file › test name]         | Passed / Failed / Untested | [Passed @ test-commit-sha]         |
| [Authorization or error path] | REQ-DOMAIN-NNN | [file › test name or none] | Passed / Failed / Untested | [result @ test-commit-sha / never] |

Latest report: [[verification/feature-YYYY-MM-DD-short-sha]]

## Mismatches

<!-- Where actual implementation contradicts expected behavior. A human decides which side changes. -->

- None

## Known risks

- [Risk] — [State] ([evidence])

## Open questions

- [Unknown claim or missing evidence]

## Source references

- `path/to/implementation.ts` — [role]
- `path/to/implementation.test.ts` — [what it covers]
- Related: [[Data Model]], [[Integration]], [[Decision]]

Checked against commit: [checked_at SHA] · Tests last run at: [verified_at SHA or never]
