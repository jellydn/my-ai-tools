# SkillEvaluator baselines

`skillspector-baselines/<skill>.yaml` records audited SkillSpector false positives for the skill of the same name in
`skills/`. Each entry is an exact fingerprint with a `reason` that says why the finding is harmless. Only the High
findings that fail Tier 1 are listed; medium and low findings stay visible.

## In CI

`.github/workflows/skill-checks.yml` sets `security-baselines: true`, so CI applies the baselines that
`skillspector-baselines.yaml` maps to each skill directory. CI reads the manifest and the baselines from the pull
request's target commit, not from the pull request. A pull request cannot approve its own exceptions: a new or changed
baseline applies only to pull requests opened after it merges. Add a line to the manifest when you add a baseline file.

## Locally

SkillEvaluator never loads a baseline by itself. Pass the file for the skill you scan:

```bash
skillevaluator validate skills/retro --tiers 1 \
  --skillspector-baseline .skillevaluator/skillspector-baselines/retro.yaml
```

## Refreshing a baseline

The files live outside the skill folders so that an edit to a skill cannot also edit its exceptions. A fingerprint
stops matching when the flagged file changes or SkillSpector is upgraded. Then review the new findings, and regenerate
the entries only if they are still harmless:

```bash
skillspector baseline skills/<skill> --no-llm --reason "Reviewed <date>: <why it is harmless>" \
  -o .skillevaluator/skillspector-baselines/<skill>.yaml
```

Remove the fingerprints of findings you did not review before you commit the file.
