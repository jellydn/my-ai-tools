// The agents' Inbox tools (`jellydn__inbox__tools__send`, `…__read`, `…__search`, `…__resolve`, `…__plans`), behind code
// mode in the namespace `jellydn__inbox__tools`. Each call holds the server's `Inbox` for its call scope (`chord`).
import {
	agentKind,
	agentTool,
	arr,
	bool,
	described,
	int,
	type JsonValue,
	obj,
	opt,
	str,
	unknown,
} from "@earendil-works/pi-roam/v1";
import { chord } from "@earendil-works/pi-roam/v1/worker";
import { answered, defineTool } from "@earendil-works/pi-roam/v1/worker/harness";
import { InboxToolsKind } from "./contract.ts";
import { Inbox, PlanState } from "./own.ts";
import type { InboxAction } from "./plannotator.ts";

/** The tools' namespace: the kind's. */
export const INBOX_TOOLS = agentKind(InboxToolsKind.name);

const tool = (verb: string) => agentTool(InboxToolsKind.name, verb);

/** The namespace's one line in every request's `codemode` section. */
export const INBOX_DESCRIPTION =
	"The person's Plannotator Inbox: leave messages, questions and plans they answer later; read their replies.";

/** What every Inbox tool needs, on demand (`api(...)`). Under code mode's 400 characters. */
export const INBOX_INSTRUCTIONS =
	"Use it for questions that can wait, blockers, finished long work and plans to annotate; ask new chat questions in " +
	"the chat. Replies do not wake you: read the thread later. Pass project_path (the folder you work in) so messages " +
	"file under that project. Fields and question blocks: `plannotator inbox --help`.";

const ProjectPath = opt(
	described(str({ min: 1 }), "The absolute path of the repository or folder you work in; messages file under it."),
);
const Ids = opt(arr(str({ min: 1 })));

/** The Inbox tools. */
export function inboxTools() {
	return [sendTool(), readTool(), searchTool(), resolveTool(), plansTool()];
}

function sendTool() {
	return defineTool({
		name: tool("send"),
		description:
			"Posts a markdown message to the person's Inbox (send_message). `body` may hold :::question blocks, which " +
			"render as answerable cards. `reply_to` (a message or thread id) writes in an existing thread; `attachments` " +
			"are files to annotate. Pass an `idempotency_key` so a rerun cannot post twice. Answers message_id, thread_id, url.",
		parameters: obj({
			body: described(str({ min: 1 }), "The message, in markdown."),
			subject: opt(described(str({ min: 1 }), "One line; used when the message starts a thread.")),
			thread: opt(described(str({ min: 1 }), "A thread name to start or continue.")),
			reply_to: opt(described(str({ min: 1 }), "A message or thread id to reply in.")),
			attachments: opt(described(arr(str({ min: 1 })), "Files to show beside the message.")),
			supersedes: Ids,
			done: Ids,
			idempotency_key: opt(str({ min: 1 })),
			project_path: ProjectPath,
		}),
		structuredOutputSchema: unknown(),
		execute: async (args, _api, context) => answered(await call("send_message", args, context)),
	});
}

function readTool() {
	return defineTool({
		name: tool("read"),
		description:
			"Reads one thread (read_thread) by `thread_id` or `message_id`: its open questions, then its newest messages, " +
			"with the person's answers. `after` (a cursor a read returned) gives only what is new. Without an id, lists " +
			"this project's threads, newest first, each with `unread` when the person wrote something you have not read.",
		parameters: obj({
			thread_id: opt(str({ min: 1 })),
			message_id: opt(str({ min: 1 })),
			after: opt(described(str({ min: 1 }), "A message id or cursor: only newer messages.")),
			limit: opt(int({ min: 1, max: 100 })),
			include_resolved: opt(bool()),
			project_path: ProjectPath,
		}),
		structuredOutputSchema: unknown(),
		replay: "safe",
		execute: async (args, _api, context) => answered(await call("read_thread", args, context)),
	});
}

function searchTool() {
	return defineTool({
		name: tool("search"),
		description:
			"Finds Inbox messages by words (search), in this project unless `all_projects`. Every word must match; a " +
			'quoted "phrase" matches exactly. Answers thread_id, message_id and a snippet per hit.',
		parameters: obj({
			query: described(str({ min: 1 }), "The words to find."),
			all_projects: opt(bool()),
			limit: opt(int({ min: 1, max: 50 })),
			project_path: ProjectPath,
		}),
		structuredOutputSchema: unknown(),
		replay: "safe",
		execute: async (args, _api, context) => answered(await call("search", args, context)),
	});
}

function resolveTool() {
	return defineTool({
		name: tool("resolve"),
		description:
			"Moves the thread of `message_id` to the person's Done list (resolve_message) once nothing in it is left to " +
			"do, wait for or ask. `resolved: false` brings it back.",
		parameters: obj({
			message_id: described(str({ min: 1 }), "Any message in the thread, or the thread id."),
			resolved: opt(bool()),
		}),
		structuredOutputSchema: unknown(),
		execute: async (args, _api, context) => answered(await call("resolve_message", args, context)),
	});
}

function plansTool() {
	return defineTool({
		name: tool("plans"),
		description:
			"Lists the plans agents sent (:::plan) and the person's verdict: open, started or sent_back. `plan` (its " +
			"message id) shows one with its steps. Only the person starts a plan or sends it back.",
		parameters: obj({
			plan: opt(described(str({ min: 1 }), "One plan's message id.")),
			thread: opt(str({ min: 1 })),
			project: opt(described(str({ min: 1 }), "A project name or path.")),
			state: opt(PlanState),
		}),
		structuredOutputSchema: unknown(),
		replay: "safe",
		execute: async (query, _api, context) =>
			answered((await chord(async (ctx) => (await ctx.get(Inbox, {})).plans(query, ctx), context)) as JsonValue),
	});
}

async function call(action: InboxAction, fields: object, context: Parameters<typeof chord>[1]): Promise<JsonValue> {
	return (await chord(async (ctx) => (await ctx.get(Inbox, {})).call({ action, fields }, ctx), context)) as JsonValue;
}
