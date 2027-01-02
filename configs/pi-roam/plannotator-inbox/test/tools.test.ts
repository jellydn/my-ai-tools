// The Inbox tools end to end: an agent on a faux model in a real session calls them from a code-mode script; the server
// runs a fake `plannotator` on PATH. The message is filed under the agent's Roam session, and the plans query reaches
// `plannotator inbox plans list`.
import assert from "node:assert/strict";
import { chmodSync, cpSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, before, it } from "node:test";
import { fileURLToPath } from "node:url";
import { BACKGROUND_CONTEXT as context } from "@earendil-works/pi-roam/v1";
import {
	TEST_MODEL_PROVIDER,
	type TestHarness,
	type TestServer,
	testHarness,
	testServer,
} from "@earendil-works/pi-roam/v1/testing";
import { fauxAssistantMessage, fauxText, fauxToolCall } from "@earendil-works/pi-roam/v1/worker";

const SOURCE = fileURLToPath(new URL("../", import.meta.url));

/**
 * The plugin as the test server loads it: its sources in a temp folder, the dependencies linked one folder above.
 * Pi Roam 1.12's build refuses a built-in contract (`/v1/harness`) reached through the plugin's own node_modules, which
 * an installed plugin never has (the running Pi serves the API), so the copy keeps node_modules out of the plugin.
 */
function pluginCopy(into: string): string {
	const root = join(into, "inbox");
	cpSync(SOURCE, root, { recursive: true, filter: (from) => !/[/\\](node_modules|test)$/.test(from) });
	symlinkSync(join(SOURCE, "node_modules"), join(into, "node_modules"), "dir");
	return root;
}

let dir: string;
let path: string | undefined;
let t: TestServer;
let h: TestHarness;

before(async () => {
	dir = mkdtempSync(join(tmpdir(), "fake-plannotator-"));
	// One line per call: its argv, then its stdin.
	writeFileSync(
		join(dir, "plannotator"),
		`#!/bin/sh
printf '%s ' "$@" >> "${dir}/calls"
printf '\\n' >> "${dir}/calls"
cat >> "${dir}/calls"
printf '\\n' >> "${dir}/calls"
case "$2" in
plans) echo '{"plans":[{"id":"msg_p","state":"open"}],"total":1,"next":null}' ;;
*) echo '{"message_id":"msg_1","thread_id":"msg_1","new_thread":true}' ;;
esac
`,
	);
	chmodSync(join(dir, "plannotator"), 0o755);
	path = process.env.PATH;
	process.env.PATH = `${dir}:${path}`;
	const root = pluginCopy(dir);
	t = await testServer({ plugins: [root, TEST_MODEL_PROVIDER] }, context);
	h = await testHarness(t, { plugins: [root] }, context);
});

after(async () => {
	try {
		await h?.close(context);
	} finally {
		await t?.close(context);
		process.env.PATH = path;
		rmSync(dir, { recursive: true, force: true });
	}
});

it("sends a message filed under the agent's session and lists open plans", async () => {
	h.respond([
		fauxAssistantMessage(
			[
				fauxToolCall("codemode", {
					code:
						'const sent = await tools.jellydn__inbox__tools__send({ body: "Build is green.", project_path: "/tmp", idempotency_key: "k1" }); ' +
						'const plans = await tools.jellydn__inbox__tools__plans({ state: "open" }); ' +
						"return { sent, plans };",
				}),
			],
			{ stopReason: "toolUse" },
		),
		fauxAssistantMessage([fauxText("Sent.")]),
	]);
	assert.equal((await h.ask("Tell the person the build is green.", context)).status, "done");

	const text = h.results()[0]!.text;
	const answer = JSON.parse(text.slice(text.indexOf("{")));
	assert.equal(answer.sent.thread_id, "msg_1");
	assert.equal(answer.plans.plans[0].id, "msg_p");

	const [sendArgv, sendStdin, plansArgv] = readFileSync(join(dir, "calls"), "utf8").split("\n");
	// The server files the message under the calling session, not under anything the agent passed.
	assert.equal(sendArgv!.trim(), `inbox call --session ${h.session} send_message -`);
	const fields = JSON.parse(sendStdin!);
	assert.deepEqual(
		{ body: fields.body, project_path: fields.project_path, idempotency_key: fields.idempotency_key },
		{ body: "Build is green.", project_path: "/tmp", idempotency_key: "k1" },
	);
	assert.equal(fields.agent_session, undefined);
	assert.equal(plansArgv!.trim(), "inbox plans list --state open --json");
});
