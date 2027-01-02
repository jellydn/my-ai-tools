---
name: pr-recap
description: "Recap a GitHub pull request, branch, commit, or local diff as an interactive Amp page with a takeaway, review order, flow diagrams, file map, and annotated diffs. Use when the user asks to recap, visualize, summarize for review, or explain the shape of a PR or diff."
builtin-tools:
  - render_pr_recap
metadata:
  author: my-ai-tools
  tags: [github, pull-requests, code-review, amp]
  audience: all
  workflow: review
---

# PR Recap

Make one Amp `pages` artifact that lets a reviewer understand the shape of a change before they read the raw diff.
You write the recap as structured data. The `render_pr_recap` tool turns it into the page, so every recap has the
same layout: takeaway first, then review order, warnings, structural views, file map, key diffs, checks, and
follow-up questions.

Do not post anything to GitHub. If the user also wants a PR comment, tell them about the `visual-pr` skill.

## 1. Resolve the target

| Input                            | Metadata and diff                                                                                                                                                                              |
| -------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| PR URL, `#42`, or `42`           | `gh pr view <t> --json number,title,url,body,author,baseRefName,headRefName,headRefOid,files` and `gh pr diff <t>`                                                                            |
| Blank                            | The current branch's PR from `gh pr view`. If there is none: `git diff --numstat "$(git merge-base origin/<default> HEAD)"` (this includes uncommitted work)                                  |
| Branch name                      | `git diff --numstat origin/<default>...<branch>`                                                                                                                                               |
| Commit SHA                       | `git show --numstat --format=%B <sha>`                                                                                                                                                         |
| Range `a..b` or `a...b`          | `git diff --numstat <range>`                                                                                                                                                                   |

- Find the default branch name without the remote prefix: `git symbolic-ref --short refs/remotes/origin/HEAD | sed "s#^origin/##"`.
- Use `--name-status` to get added, deleted, and renamed files. For a PR, `files[].changeType` gives the same data.
- Set `source.inWorkspace` to `true` only when the diff is this thread's checkout: local changes, or a PR whose
  `headRefOid` equals `git rev-parse HEAD`. Then the page shows "View changes" buttons that open Amp's Changes pane.
  Otherwise the page links to GitHub.
- If `gh` is not signed in or the PR is in a repository you cannot read, stop and tell the user.

## 2. Understand the change

- Read the complete diff. For a large diff, read it file by file with `git diff <range> -- <path>`.
- Read enough surrounding code to know who calls the changed code and what contract it keeps. For a PR that is not
  checked out, get files with `gh api "repos/<owner>/<repo>/contents/<path>?ref=<headRefOid>" --jq .content | base64 -d`.
- Read the PR body, linked issues, and `gh pr checks <t>` for CI results.
- Find what a reviewer needs: changed contracts (API, schema, config, CLI flags, types), moved responsibilities,
  new runtime paths, risky lines, and missing tests.

## 3. Write the recap

Write real names from the diff. Do not invent numbers: take `additions` and `deletions` from numstat.

- `takeaway`: one sentence about what the change does for its users. It is the page heading, so keep it to about
  ten words.
- `why`: one sentence about the problem it solves.
- `risk`: `high` when it changes data, auth, money, migrations, public APIs, or concurrency; `medium` for shared
  code with weak tests; else `low`. Give the reason in a few words.
- `reviewOrder`: two to five files in the order a reviewer should read them, each with why it comes first. Start
  with the contract or entry point, not with tests or generated files.
- `notes`: only real reviewer warnings, such as migrations, compatibility breaks, deliberate omissions, surprising
  decisions, or behavior that needs a manual check. Leave the list empty when there are none.
- `views`: one to three structural views. Pick the views that explain this change:
  - `flow` for a call path, data flow, or request lifecycle. Use 3 to 9 nodes. Mark nodes `added`, `changed`, or
    `removed`; leave unchanged context nodes unmarked.
  - `code` with `language: "diff"` for a changed data shape, type, config, or shallow file tree. Use the real
    language to show a complete new contract. Keep each view under about 15 lines.
  - `table` for API endpoints, schema columns, flags, or before/after behavior.
- `files`: every changed file. Add a `summary` of a few words only where the path does not explain itself.
- `excerpts`: up to five hunks copied exactly from the diff. Pick the lines with the judgment calls. `why` says why
  the hunk matters, not what it does.
- `checks`: CI or test commands with `pass`, `fail`, or `not run`. Include only results you saw.
- `questions`: two to four follow-ups the reviewer may want to send you, such as "Add a test for the empty cart
  case in checkout.ts". The page shows each with an Ask button.

For a tiny diff (one or two files, under about 50 lines), keep the recap short: one view or none, and few excerpts.

## 4. Render and publish

1. Make sure the repository's local exclude file ignores `/.amp/in/`:
   `grep -qxF '/.amp/in/' "$(git rev-parse --git-path info/exclude)" || echo '/.amp/in/' >> "$(git rev-parse --git-path info/exclude)"`.
2. Call `render_pr_recap` with `outputPath` set to
   `<workspace root>/.amp/in/artifacts/pr-recap-<repo>-<id>-<head7>.html`, where `<repo>` is the repository name,
   `<id>` is the PR number or a short branch or commit name, and `<head7>` is the first seven characters of the head
   commit. The name ties the file to the exact code it recaps, so another recap cannot overwrite it. Fix the data and
   call it again if it reports an error.
3. When a browser tool such as `agent-browser` is available, open the file and look at it at desktop width and 390px
   wide. Fix overflow, long flow labels, and empty sections. If you cannot check it, say so in your reply.
4. Publish with the `artifact` tool: `action: "publish"`, `kind: "pages"`, `content_path` set to the file, and a two
   to four word title such as "Checkout retry recap". To update an earlier recap of the same change, list the
   thread's artifacts and publish to the same `artifact_id` with its `base_revision`.

## 5. Reply

Embed the page on its own line with image syntax, such as `![Checkout retry recap](URL)`. Then write one to three
lines: the risk level and its reason, and where the reviewer should start. Do not repeat the page.
