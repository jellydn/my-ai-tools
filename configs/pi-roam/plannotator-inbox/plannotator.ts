// Runs the Plannotator CLI on the Pi Roam machine: one process per call, JSON in on stdin, one JSON value out on stdout
// (`plannotator inbox call`, `plannotator inbox plans --json`). Server-only: it spawns a process.
import { spawn } from "node:child_process";
import { homedir } from "node:os";
import { delimiter, join } from "node:path";
import { invalid } from "@earendil-works/pi-roam/v1";

/** How long one call may take; a stopped Inbox starts in the background first. */
export const CALL_TIMEOUT_MS = 30_000;

const INSTALL_URL = "https://plannotator.ai/docs/getting-started/installation/";

/** The Inbox actions the tools reach through `plannotator inbox call`. */
export type InboxAction = "send_message" | "read_thread" | "search" | "resolve_message";

/** What `plannotator inbox plans` takes: one plan by id, else a filtered list. */
export interface PlansQuery {
	plan?: string;
	thread?: string;
	project?: string;
	state?: string;
}

/**
 * `plannotator inbox call --session <session> <action> -`: the fields go on stdin, so no shell quoting touches them.
 * Plannotator takes who is calling only from `--session` (it refuses `agent_session` in the fields).
 */
export function callArgs(action: InboxAction, session: string): string[] {
	return ["inbox", "call", "--session", session, action, "-"];
}

/** `plannotator inbox plans show|list … --json`. */
export function plansArgs({ plan, thread, project, state }: PlansQuery): string[] {
	const args = ["inbox", "plans", plan === undefined ? "list" : "show"];
	if (plan !== undefined) args.push(plan);
	if (thread !== undefined) args.push("--thread", thread);
	if (project !== undefined) args.push("--project", project);
	if (state !== undefined) args.push("--state", state);
	return [...args, "--json"];
}

/** Runs `plannotator <args>` and answers its stdout as JSON; a refusal or failure throws with Plannotator's reason. */
export function runPlannotator(args: string[], stdin = "", env: NodeJS.ProcessEnv = process.env): Promise<unknown> {
	// A Roam server under launchd or systemd often lacks ~/.local/bin on PATH, where Plannotator installs.
	const PATH = [env.PATH, join(env.HOME ?? homedir(), ".local", "bin")].filter(Boolean).join(delimiter);
	return new Promise((resolve, reject) => {
		const child = spawn("plannotator", args, { env: { ...env, PATH }, stdio: ["pipe", "pipe", "pipe"] });
		let stdout = "";
		let stderr = "";
		const timer = setTimeout(() => child.kill("SIGKILL"), CALL_TIMEOUT_MS);
		child.stdout.setEncoding("utf8").on("data", (chunk: string) => {
			stdout += chunk;
		});
		child.stderr.setEncoding("utf8").on("data", (chunk: string) => {
			stderr += chunk;
		});
		child.on("error", (error: NodeJS.ErrnoException) => {
			clearTimeout(timer);
			reject(
				inboxError(
					error.code === "ENOENT"
						? `plannotator is not installed on the Pi Roam machine: ${INSTALL_URL}`
						: error.message,
				),
			);
		});
		child.on("close", (code, signal) => {
			clearTimeout(timer);
			if (signal !== null)
				return reject(inboxError(`plannotator did not answer within ${CALL_TIMEOUT_MS / 1000} s`));
			// Exit 1 is a refusal or no Inbox, 2 bad usage; either way stderr's last line is `<code>: <message>`.
			if (code !== 0) return reject(inboxError(lastLine(stderr) ?? `plannotator exited with ${code}`));
			try {
				resolve(JSON.parse(stdout));
			} catch {
				reject(inboxError("plannotator answered without JSON"));
			}
		});
		child.stdin.on("error", () => {});
		child.stdin.end(stdin);
	});
}

function lastLine(text: string): string | undefined {
	return text.trim().split("\n").pop()?.trim() || undefined;
}

function inboxError(message: string) {
	return invalid("args", `plannotator inbox: ${message}`);
}
