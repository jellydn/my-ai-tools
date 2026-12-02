# Codebase Wiki — Schema

This file tells agents how this wiki is structured and how to keep it accurate. The wiki tracks business features, requirements, implementation, and verification for one Git repository. Edit the project section as the codebase changes.

## Project

**Repository:** [owner/name]

**Purpose:** [What the system does and for whom]

**Test command:** [e.g., `bun test`, `pytest`, `go test ./...`]

**Requirement sources:** [e.g., `docs/prd/`, issue tracker labels, ADRs]

**Requirement ID format:** `REQ-<DOMAIN>-<NNN>` (e.g., `REQ-ORDER-003`)

**Started:** [YYYY-MM-DD] at commit [short-sha]

---

## Directory Structure

```
AGENTS.md         # This file
index.md          # Catalog of every page with a one-line summary
overview.md       # System purpose, users, and main parts
log.md            # Append-only action log with commit SHAs
architecture/     # Modules, layers, runtime topology
features/         # One page per business feature
business-rules/   # Requirements by domain, with REQ IDs and approval state
data-models/      # Entities, schemas, state machines
integrations/     # External services, queues, webhooks
decisions/        # Links to ADRs or short decision records
verification/     # Verification reports, one per verify run
```

Do not copy source code into the wiki. Cite it. Git is the source history.

---

## Claim States

Every claim on every page ends with one state and its evidence:

| State    | Meaning                                                    | Required evidence                         |
| -------- | ---------------------------------------------------------- | ----------------------------------------- |
| Observed | The source code shows it.                                  | `path:line` or `path#symbol`              |
| Verified | An executed test on a clean tree shows it.                 | Test ID, command, result, test commit SHA |
| Inferred | Reasoned, not confirmed in code.                           | The basis for the inference               |
| Unknown  | Not established.                                           | The open question                         |
| Stale    | The evidence set changed after the commit the claim cites. | The commit range or uncommitted files     |

Format: `<claim> — <State> (<evidence>)`

Rules:

- Reading a test file is Observed. Only an executed test on a clean tree (local run or CI run for that exact commit) is Verified.
- A test run with uncommitted changes is provisional. Check `git status --porcelain --untracked-files=all --ignored=matching -- ':/' ':(top,exclude)<wiki-dir>'`: a tracked change anywhere, or an untracked file in the evidence set or the test paths, makes the tree dirty. Ignored files show as `!!`: those the tests read as input (for example `.env.test`, or a whole `!! fixtures/` directory in a test path) also count, and so do build outputs the tests use unless the test command rebuilt them in this run; caches do not. Other untracked files are listed but do not block. Check again after the tests; a tracked file the tests changed makes the run dirty. Such a run is provisional. Record it as `dirty (base <sha>)`. It never makes a claim Verified, a scenario Passed or Failed, or a requirement Met.
- Expected behavior cites a REQ ID. When code differs, record a mismatch. Do not edit expected behavior to match code.
- Acceptance scenarios come from the requirement text, written before you read the tests. Passing tests that match no scenario are not coverage.
- Scenarios are Passed, Failed, or Untested. Passed and Failed need a clean test run that is not Stale. Keep the last result and its commit in Last run.
- A requirement is Met only when it is approved, has at least one scenario, and every scenario Passed. A draft requirement is never Met.

---

## Page Frontmatter

```yaml
---
title: "Order Cancellation"
type: feature | business-rule | architecture | data-model | integration | decision | verification
status: active | removed
requirements: [REQ-ORDER-003]
sources: [src/orders/cancel.ts, src/orders/cancel.test.ts]
depends_on: [src/auth/session.ts, src/middleware/auth.ts, src/db/orders.ts, migrations/, package-lock.json, .env.test]
ignored_hashes: { .env.test: <full output of git hash-object .env.test> } # one entry per ignored file; for an ignored directory, one per file in it
checked_at: 4f2a9c1 # Commit at which the claims were last read against the code
verified_at: 4f2a9c1 # Clean commit at which the tests last ran; empty if never
updated: YYYY-MM-DD
---
```

`depends_on` lists what the sources rely on outside the page: imported modules, shared middleware and utilities, environment and config files, lockfiles, and database migrations or schemas. Write `[]` when you checked and there is nothing. Keep `depends_on` as plain paths, because the staleness commands pass them to git. For each ignored file in it (for example `.env.test`), also record `ignored_hashes: {path: <full git hash-object output>}`, and for an ignored directory one entry per file in it (`git ls-files --others --ignored --exclude-standard -- <dir>`): no commit pins an ignored file, so it is Stale when its hash changes or it is missing, and an ignored directory is also Stale when it has a file with no entry. A missing field means the staleness check is incomplete.

Updating `checked_at` never changes `verified_at` or the commit of an earlier test result.

A claim that cites commit `<sha>` (`checked_at` for Observed claims, its test commit for Verified claims and scenario results) is Stale when either command prints a file (other than an `!!` entry whose hash still matches `ignored_hashes`), or when a file in `ignored_hashes` has a different hash or is missing, or when `git ls-files --others --ignored --exclude-standard -- <dir>` lists a file in an ignored `depends_on` directory that has no `ignored_hashes` entry:

Run both from the repository root (`cd "$(git rev-parse --show-toplevel)"`), because `sources` and `depends_on` are repository-relative paths.

```bash
git diff --name-only <sha>..HEAD -- <sources> <depends_on>
git status --porcelain --untracked-files=all --ignored=matching -- <sources> <depends_on>
```

When the `codebase-wiki` skill is installed, its `scripts/evidence.sh` runs these checks: `dirty` for the clean-tree check, `stale <page>` for staleness, `hash <path>...` for `ignored_hashes`, and `range` and `checkpoint` for sync.

---

## Business Rules

Each `business-rules/<domain>.md` lists requirements:

```markdown
### REQ-ORDER-003 — Customers cancel their own unfilled orders

- Source: docs/prd/orders.md#cancellation
- Approved: yes (by @owner, YYYY-MM-DD)
- Features: [[Order Cancellation]]
```

Agents may add drafts with `Approved: no` and state Inferred. Only a human sets `Approved: yes`: the user confirms it, or the source document records the approval. Cite who and when. Never write `Approved: yes (assumed)`; when unsure, keep `Approved: no` and ask.

---

## Cross-references

Link wiki pages with `[[Page Name]]`. Link code with repository-relative paths, never absolute paths.

---

## Log

Append one entry per action:

```
## [YYYY-MM-DD] <action> | <commit or range> | <summary>
```

A `sync` entry moves the checkpoint to the end of its range. Use it only when the range covers every change since the previous checkpoint. Commits that touch only the wiki directory count as covered. Otherwise log `sync-partial`, which leaves the checkpoint where it was.

```bash
grep -E "^## \[.*\] (init|sync) \|" log.md | tail -1   # current checkpoint
grep "^## \[.*\] sync-partial" log.md                  # partial ranges
grep "^## \[.*\] verify" log.md                        # all verify runs
```

---

## Workflows

Follow the `codebase-wiki` skill for `init`, `sync`, `query`, `verify`, `impact`, `lint`, and `status`. Project-specific additions:

- [e.g., "Run `bun test src/<domain>` for domain-scoped verification."]
- [e.g., "Payment features also require checking `integrations/stripe.md`."]
