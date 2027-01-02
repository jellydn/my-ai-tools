// The Plannotator CLI runner against a fake `plannotator` on PATH: what it runs, what it sends on stdin, and how a
// refusal, a missing binary and a non-JSON answer reach the agent.
import assert from "node:assert/strict";
import { chmodSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, it } from "node:test";
import { callArgs, plansArgs, runPlannotator } from "../plannotator.ts";

let dir: string;
let env: NodeJS.ProcessEnv;

before(() => {
	dir = mkdtempSync(join(tmpdir(), "fake-plannotator-"));
	// Records argv and stdin, then behaves as FAKE_MODE says.
	writeFileSync(
		join(dir, "plannotator"),
		`#!/bin/sh
printf '%s\\n' "$@" > "${dir}/argv"
cat > "${dir}/stdin"
case "$FAKE_MODE" in
refuse) echo "starting..." >&2; echo "inbox_off: The Inbox is off on this computer." >&2; exit 1 ;;
garbage) echo "not json" ;;
*) echo '{"message_id":"msg_1","thread_id":"msg_1"}' ;;
esac
`,
	);
	chmodSync(join(dir, "plannotator"), 0o755);
	env = { PATH: `${dir}:/usr/bin:/bin`, HOME: dir };
});
after(() => rmSync(dir, { recursive: true, force: true }));

it("sends the fields on stdin to `inbox call --session <id> <action> -` and answers the JSON", async () => {
	const fields = JSON.stringify({ body: 'it\'s done; "quoted" $HOME' });
	const answer = await runPlannotator(callArgs("send_message", "ses_1"), fields, env);
	assert.deepEqual(answer, { message_id: "msg_1", thread_id: "msg_1" });
	assert.deepEqual(readFileSync(join(dir, "argv"), "utf8").trim().split("\n"), [
		"inbox",
		"call",
		"--session",
		"ses_1",
		"send_message",
		"-",
	]);
	// No shell touches the body: quotes and $HOME arrive as written.
	assert.equal(readFileSync(join(dir, "stdin"), "utf8"), fields);
});

it("asks for one plan with show and for a filtered list with list", () => {
	assert.deepEqual(plansArgs({ plan: "msg_9", thread: "msg_2" }), [
		"inbox",
		"plans",
		"show",
		"msg_9",
		"--thread",
		"msg_2",
		"--json",
	]);
	assert.deepEqual(plansArgs({ state: "open", project: "repo" }), [
		"inbox",
		"plans",
		"list",
		"--project",
		"repo",
		"--state",
		"open",
		"--json",
	]);
});

it("turns a refusal into an error with Plannotator's last stderr line", async () => {
	await assert.rejects(runPlannotator(callArgs("read_thread", "ses_1"), "{}", { ...env, FAKE_MODE: "refuse" }), {
		message: /plannotator inbox: inbox_off: The Inbox is off on this computer\./,
	});
});

it("says how to install Plannotator when the binary is missing", async () => {
	await assert.rejects(runPlannotator(callArgs("search", "ses_1"), "{}", { PATH: "/usr/bin:/bin", HOME: dir }), {
		message: /plannotator is not installed on the Pi Roam machine/,
	});
});

it("refuses an answer that is not JSON", async () => {
	await assert.rejects(runPlannotator(callArgs("search", "ses_1"), "{}", { ...env, FAKE_MODE: "garbage" }), {
		message: /answered without JSON/,
	});
});
