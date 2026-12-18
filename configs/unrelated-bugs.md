## Unrelated Bugs

- If you find a bug that is not related to the current change, do not stop to fix it.
- Tell me about it in one line.
- Open a GitHub issue with `gh issue create --label agent-found --title "<title>" --body-file - <<'EOF'`, then the body, then a line with only `EOF`. The quoted `'EOF'` stops the shell from running backticks or `$(...)` in the body. Do not put backticks or `$` in the title. Include the file path, the symptom, and how to reproduce it.
- If the `agent-found` label does not exist, create it first with `gh label create agent-found --description "Bug found by an agent during unrelated work"`.
- If you cannot create the issue, list the bug in your final message.
