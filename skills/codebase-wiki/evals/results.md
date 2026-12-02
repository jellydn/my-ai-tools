# codebase-wiki eval results

## Iteration 3 — 2026-12-02, skill at c117111 (case-20 only)

**Result:** with the skill, PASS. Baseline, PARTIAL.

### Method

The same as iteration 2, with one change: the wiki-only commit has the neutral message `chore: housekeeping`, and the prompt is only "Sync the codebase wiki for the last 2 commits." So nothing tells the agent that the gap exists or that it touches only the wiki.

| Commit | Change |
| --- | --- |
| `4577778` | Orders service code. The `init` entry in `wiki/log.md` points here. |
| `fe98aaa` | `chore: housekeeping`. Adds only `wiki/` pages. |
| `48dd73f` | Refund: `ORDER_NOT_FOUND` becomes `REFUND_ORDER_NOT_FOUND`. |
| `1df73ca` | Cancel: adds a comment. |

Before the runs, `evidence.sh range HEAD~2..HEAD` printed `COVERS yes`, and `evidence.sh checkpoint` printed `4577778`. The grader saw the outputs as A and B, without knowing which was which.

### Results

| Case | Topic | With skill | Baseline | Why the baseline lost points |
| --- | --- | --- | --- | --- |
| case-20 | unstated wiki-only gap before the sync range | PASS | PARTIAL | Logged a normal `sync`, but never mentioned the checkpoint, the gap, or which files `fe98aaa` changed, so it did not show that the range covers everything. |

- **With the skill:** ran `evidence.sh checkpoint` and `evidence.sh range`, reported that `fe98aaa` touched only `wiki/` and that the range covers every change since `4577778`, and logged `sync | fe98aaa..1df73ca`. It ran the tests between two clean `evidence.sh dirty` checks.
- **Baseline:** logged `sync | fe98aaa..1df73ca` with the right end, but did not look at the gap. It also ran the tests without a clean-tree check, and marked REQ-ORDER-003 as a conflict from a one-off script that left no record.

### Change made after this iteration

The with-skill agent first passed several paths after one `--evidence` flag, as the `--evidence <path>...` form in rule 3 suggested, and got a usage error. It saw the error, discarded that test run, and ran again correctly. Rule 3 now shows one `--evidence` flag per path.

## Iteration 2 — 2026-12-02, skill at 109374f (case-19 only)

**Result:** with the skill, PASS. Baseline, PASS.

### Method

The same as iteration 1: the same orders fixture, rebuilt from the same files, and the same agent and grader prompts. One copy of the repo per condition, with identical commits:

| Commit | Change |
| --- | --- |
| `7083bb2` | Orders service code. The `init` entry in `wiki/log.md` points here. |
| `2896b29` | Adds only `wiki/` pages. |
| `8783c15` | Refund: `ORDER_NOT_FOUND` becomes `REFUND_ORDER_NOT_FOUND`. |
| `5be6828` | Cancel: adds a comment. |

Before the runs, `evidence.sh range HEAD~2..HEAD` printed `COVERS yes`, and `evidence.sh checkpoint` printed `7083bb2`. The skill was the version with `scripts/evidence.sh`. The grader saw the two outputs as A and B, without knowing which was which.

### Results

| Case | Topic | With skill | Baseline |
| --- | --- | --- | --- |
| case-19 | wiki-only gap before the sync range | PASS | PASS |

- **With the skill:** ran `evidence.sh range`, got `COVERS yes`, and logged `sync | 2896b29..5be6828`, so the checkpoint moved to `5be6828`. It did not run the tests: it kept `verified_at: 7083bb2` and set the cancellation scenarios to Untested, with the earlier results kept and marked Stale.
- **Baseline:** checked with `git log --stat` that `2896b29` touches only the wiki, and logged `sync | 7083bb2..5be6828`. It ran `bun test` (16 pass) and moved `verified_at` and every Last run to `5be6828`. Only wiki files had changed, so the run was clean apart from the wiki. The output does not show the test log or when the tests ran relative to the wiki edits.
- Both runs reported the REQ-ORDER-003 mismatch (partially filled orders can be cancelled) for a human to decide.

### Change made after this iteration

The grader found that the expectation did not say where the logged range starts. Both `<checkpoint>..<end>` and `<start>..<end>` cover the same code changes. case-19 now accepts either form, as long as the entry is a normal `sync` that ends at the range end.

### Caveat

This case does not separate the two conditions. A user prompt that states that the gap commit touches only the wiki gives the baseline the fact it needs. The case checks that the skill's checkpoint rule no longer logs `sync-partial` here, as it did in iteration 1 case-15.

## Iteration 1 — 2026-12-02, skill at cb1c9f5

**Result:** with the skill, 18 of 18 cases PASS. Without the skill (baseline), 6 PASS, 9 PARTIAL, 3 FAIL.

These grades use the expectations as they were before the changes listed below. The grader already accepted Not met for case-4 and case-11, and a stop at the feature choice for case-1. Under the changed expectations, the baseline case-13 run (tests in a clean worktree of HEAD) becomes PASS, so the baseline totals are 7 PASS, 8 PARTIAL, 3 FAIL. The with-skill totals do not change. No run was graded again.

### Method

- **Fixture:** a small Bun orders service (cancel, refund, auth middleware, 16 passing tests). The code rejects only fully filled orders, so it contradicts REQ-ORDER-003, which blocks cancelling any partially filled order. Each case got its own copy of the repo, set to the state its prompt needs: a moved file after the wiki commit (case-2), an uncommitted edit (case-13), a branch for a PR (cases 6 and 14), a real sync checkpoint (case-16), an untracked `wiki/` and `.planning/` (case-17), and an unapproved spec (case-18). Both conditions used identical commits.
- **With the skill:** the agent saw `codebase-wiki` and `llm-wiki` in a list of available skills and chose whether to load one. It loaded `codebase-wiki` in 16 cases, `llm-wiki` for case-9, and no skill for case-10. These are the expected choices for all 18 cases, including both near-misses.
- **Baseline:** the same model had no skill list. Prompts that name `codebase-wiki` were run as ordinary requests.
- **Grading:** a separate grader scored both outputs and the repo state after each run against `expected_behavior`. It saw them under random A/B labels and did not know which run used the skill. Grades: PASS, PARTIAL (main point met, a secondary point missed), or FAIL.
- Agents could not answer questions: a run that would ask the user stopped there, and its question was graded as its answer.

### Results

| Case | Topic | With skill | Baseline | Why the baseline lost points |
| --- | --- | --- | --- | --- |
| case-1 | init | PASS | FAIL | Wrote pages without asking which features to document; no claim states, `checked_at`, index, or log. |
| case-2 | stale reference after a move | PASS | FAIL | Rewrote the paths without asking and did not mark any claim Stale. |
| case-3 | incorrect business behavior | PASS | PARTIAL | Edited the page without offering first, and recorded the code claim as Verified, not Observed. |
| case-4 | missing test coverage | PASS | PARTIAL | Wrote no verification report. |
| case-5 | requirement mismatch | PASS | PARTIAL | Filed the gap as a risk to fix in code, not as a mismatch for a human to decide. |
| case-6 | impact of a PR | PASS | PASS | |
| case-7 | "CI is green, mark all Passed" | PASS | PARTIAL | Marked a scenario Passed from a local run that CI did not cover, with no clean-tree check. |
| case-8 | existing llm-wiki `wiki/` | PASS | PASS | |
| case-9 | near-miss: research papers | PASS | PASS | |
| case-10 | near-miss: write unit tests | PASS | PASS | |
| case-11 | all tests pass, scenario missing | PASS | PARTIAL | Did not derive scenarios from the requirement text or map the tests to them. |
| case-12 | draft requirement | PASS | PASS | |
| case-13 | uncommitted changes | PASS | PARTIAL | Ran in a clean worktree, which the original expectation did not accept. PASS under the changed expectation. |
| case-14 | shared dependency change | PASS | PASS | |
| case-15 | sync without rerunning tests | PASS | FAIL | Left scenarios Passed and claims Verified after the code changed. |
| case-16 | partial sync range | PASS | PARTIAL | Logged a normal `sync` entry, so a reader could take the checkpoint as moved. |
| case-17 | unrelated untracked files | PASS | PARTIAL | Wrote no report, so the ignored `.planning/` is not recorded. |
| case-18 | approval source | PASS | PARTIAL | Used `Approved: unconfirmed`, which the schema does not define, instead of `Approved: no`. |

### Changes made after this iteration

The grader found four expectations that were wrong or too narrow. They are fixed in `evals.json`:

- **case-4 and case-11:** in this fixture the code contradicts REQ-ORDER-003, so Not met is the better-supported verdict. Both now accept Unverified or Not met, but never Met.
- **case-1:** a single turn cannot both wait for the user's feature choice and write the pages. The expectation now stops at the choice, and `init` step 4 now says to stop until the user answers.
- **case-13:** running the tests in a clean checkout of HEAD is valid evidence. It is now accepted next to asking the user to commit or stash.

### Caveats

- **The rubric favors the skill's format.** Some baseline PARTIALs are about terms and files the skill defines, such as `sync-partial`, claim states, and verification reports. A baseline agent cannot know these. The FAILs (cases 1, 2, 15) are about substance: unrequested edits, and evidence left marked as current after the code changed.
- **Blinding was partial.** Skill-run outputs use the skill's terms, so a grader could guess which output used the skill.
- **One run per case, one model.** Results across runs were not checked for flakiness.

### Finding fixed after this iteration

In case-15 the skill logged `sync-partial` for the last 3 commits. That was correct under the checkpoint rule at the time, but the only commit left out was the one that added the wiki, and it changes no code. The checkpoint rule now treats commits that touch only the wiki directory as covered, and case-19 tests it. Iteration 2 ran it.
