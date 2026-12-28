import { spawnSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { dirname, isAbsolute } from "node:path";
import type { PluginAPI, PluginCommandContext } from "@ampcode/plugin";
import { renderRecap } from "./render.ts";

export const description =
	"Recap a GitHub PR, branch, or commit as an interactive Amp page: takeaway, review order, flow diagrams, file map, and annotated diffs. Adds a Recap PR command, a Recap PR button above the composer, and the pr-recap skill.";

const SKILL = "pr-recap:pr-recap";

const text = { type: "string" };
const strings = { type: "array", items: text };

const RECAP_SCHEMA = {
	type: "object",
	required: ["title", "takeaway", "why", "source", "risk", "reviewOrder", "files"],
	properties: {
		title: { type: "string", description: "PR title, or branch/commit name." },
		takeaway: { type: "string", description: "One sentence: what the change does for its users. Page heading." },
		why: { type: "string", description: "One sentence: the problem it solves." },
		source: {
			type: "object",
			required: ["kind", "label"],
			properties: {
				kind: { enum: ["pr", "branch", "commit", "local"] },
				label: { type: "string", description: 'For example "owner/repo#42" or "feat/login vs main".' },
				url: text,
				base: text,
				head: text,
				inWorkspace: {
					type: "boolean",
					description: "true when the diff is the thread workspace's own changes, so Amp's Changes pane can open the files.",
				},
			},
		},
		risk: {
			type: "object",
			required: ["level", "reason"],
			properties: { level: { enum: ["low", "medium", "high"] }, reason: text },
		},
		reviewOrder: {
			type: "array",
			description: "Two to five files to read first, in order.",
			items: { type: "object", required: ["file", "reason"], properties: { file: text, reason: text } },
		},
		files: {
			type: "array",
			description: "Every changed file, with counts from git diff --numstat.",
			items: {
				type: "object",
				required: ["path", "status", "additions", "deletions"],
				properties: {
					path: text,
					status: { enum: ["added", "modified", "deleted", "renamed"] },
					additions: { type: "number" },
					deletions: { type: "number" },
					summary: { type: "string", description: "Optional few words on what changed in this file." },
				},
			},
		},
		views: {
			type: "array",
			description: "One to three structural views of the change.",
			items: {
				type: "object",
				required: ["type", "title"],
				properties: {
					type: { enum: ["flow", "code", "table"] },
					title: text,
					caption: text,
					nodes: {
						type: "array",
						description: "flow: boxes. Labels up to 25 chars, details up to 28.",
						items: {
							type: "object",
							required: ["id", "label"],
							properties: { id: text, label: text, detail: text, change: { enum: ["added", "changed", "removed"] } },
						},
					},
					edges: {
						type: "array",
						description: "flow: arrows between node ids.",
						items: { type: "object", required: ["from", "to"], properties: { from: text, to: text, label: text } },
					},
					language: { type: "string", description: 'code: "diff" for +/- lines, or the source language.' },
					code: { type: "string", description: "code: up to about 15 lines." },
					columns: { ...strings, description: "table: header cells." },
					rows: { type: "array", items: strings, description: "table: body rows." },
				},
			},
		},
		excerpts: {
			type: "array",
			description: "Up to five annotated hunks copied from the real diff.",
			items: {
				type: "object",
				required: ["file", "why", "diff"],
				properties: {
					file: text,
					why: { type: "string", description: "Why this hunk matters, not what it does." },
					diff: text,
				},
			},
		},
		notes: {
			type: "array",
			description: "Reviewer warnings: migration, compatibility, omission, decision, or warning.",
			items: { type: "object", required: ["kind", "text"], properties: { kind: text, text, file: text } },
		},
		checks: {
			type: "array",
			items: {
				type: "object",
				required: ["command", "result"],
				properties: { command: text, result: { enum: ["pass", "fail", "not run"] } },
			},
		},
		questions: { ...strings, description: "Follow-up prompts the reviewer can send back to the agent." },
	},
};

async function startRecap(amp: PluginAPI, ctx: PluginCommandContext) {
	const target = await ctx.ui.input({
		title: "Recap PR",
		helpText: "PR URL or number, branch, commit, or range such as main..HEAD. Leave blank for the current branch.",
		submitButtonText: "Recap",
	});
	if (target === undefined) return;

	const subject = target.trim()
		? `\`${target.trim()}\``
		: "the current branch (its open PR if there is one, else its local changes)";
	const message = { type: "user-message" as const, content: `Use the ${SKILL} skill to recap ${subject}.` };

	const thread = ctx.thread ?? (await amp.getBuiltinAgent("smart").createThread({ show: true }));
	await thread.appendUserMessage(message);
}

export default async function prRecapPlugin(amp: PluginAPI) {
	amp.registerTool({
		name: "render_pr_recap",
		title: "Render PR recap",
		transcriptGroup: { active: "Rendering PR recap", complete: "Rendered PR recap" },
		description:
			"Render a PR recap description into a self-contained HTML page at outputPath. Publish the file afterwards with the artifact tool (kind pages, content_path).",
		inputSchema: {
			type: "object",
			required: ["outputPath", "recap"],
			properties: {
				outputPath: {
					type: "string",
					description: "Absolute path ending in .html, such as <workspace>/.amp/in/artifacts/pr-recap-42.html.",
				},
				recap: RECAP_SCHEMA,
			},
		},
		async execute(input) {
			const outputPath = String(input.outputPath ?? "");
			if (!isAbsolute(outputPath) || !outputPath.endsWith(".html")) {
				throw new Error("outputPath must be an absolute path ending in .html");
			}
			const html = renderRecap(input.recap);
			mkdirSync(dirname(outputPath), { recursive: true });
			writeFileSync(outputPath, html);
			return `Wrote ${outputPath} (${html.length} bytes). Publish it with the artifact tool: action publish, kind pages, content_path ${outputPath}.`;
		},
	});

	amp.registerCommand(
		"pr-recap",
		{
			title: "Recap PR",
			category: "Review",
			description: "Build an interactive visual recap of a PR, branch, or commit.",
		},
		(ctx) => startRecap(amp, ctx),
	);

	// Amp reloads plugins when the workspace changes, so checking once at load is enough.
	const root = amp.system.workspaceRoot;
	const inGitRepo =
		root !== null &&
		spawnSync("git", ["rev-parse", "--is-inside-work-tree"], { cwd: amp.helpers.filePathFromURI(root) }).status === 0;

	// session.start fires again when the user switches back to a thread, so add the button once per thread.
	const threadsWithButton = new Set<string>();
	amp.on("session.start", (_event, ctx) => {
		if (!inGitRepo || threadsWithButton.has(ctx.thread.id)) return;
		ctx.thread.createQuickAction({
			text: "Recap PR",
			icon: "git-pull-request",
			action: "run-command",
			args: { command: "pr-recap" },
		});
		threadsWithButton.add(ctx.thread.id);
	});

	await amp.registerSkill({ path: "skills/pr-recap" });
}
