// Turns a recap description into one self-contained, offline HTML page for an Amp `pages` artifact.

import { createHash } from "node:crypto";

export type NodeChange = "added" | "changed" | "removed";

export interface RecapFile {
	path: string;
	status: "added" | "modified" | "deleted" | "renamed";
	additions: number;
	deletions: number;
	summary?: string;
}

export interface FlowView {
	type: "flow";
	title: string;
	caption?: string;
	nodes: { id: string; label: string; detail?: string; change?: NodeChange }[];
	edges: { from: string; to: string; label?: string }[];
}

export interface CodeView {
	type: "code";
	title: string;
	caption?: string;
	language?: string;
	code: string;
}

export interface TableView {
	type: "table";
	title: string;
	caption?: string;
	columns: string[];
	rows: string[][];
}

export type RecapView = FlowView | CodeView | TableView;

export interface Recap {
	title: string;
	takeaway: string;
	why: string;
	source: {
		kind: "pr" | "branch" | "commit" | "local";
		label: string;
		url?: string;
		base?: string;
		head?: string;
		inWorkspace?: boolean;
	};
	risk: { level: "low" | "medium" | "high"; reason: string };
	reviewOrder: { file: string; reason: string }[];
	files: RecapFile[];
	views?: RecapView[];
	excerpts?: { file: string; why: string; diff: string }[];
	notes?: { kind: string; text: string; file?: string }[];
	checks?: { command: string; result: "pass" | "fail" | "not run" }[];
	questions?: string[];
}

const REQUIRED_TEXT = ["title", "takeaway", "why"] as const;

export function validateRecap(input: unknown): Recap {
	if (!input || typeof input !== "object") throw new Error("recap must be an object");
	const recap = input as Recap;
	for (const key of REQUIRED_TEXT) {
		if (typeof recap[key] !== "string" || !recap[key].trim()) throw new Error(`recap.${key} must be a non-empty string`);
	}
	if (!recap.source?.label) throw new Error("recap.source.label is required");
	if (recap.source.url && !/^https?:\/\//i.test(recap.source.url))
		throw new Error("recap.source.url must be an http or https URL");
	if (!["low", "medium", "high"].includes(recap.risk?.level))
		throw new Error("recap.risk.level must be low, medium, or high");
	if (!Array.isArray(recap.files) || recap.files.length === 0)
		throw new Error("recap.files must list the changed files");
	if (!Array.isArray(recap.reviewOrder)) throw new Error("recap.reviewOrder must be an array");
	for (const view of recap.views ?? []) {
		const name = `view "${view.title}"`;
		if (view.type === "code") {
			if (typeof view.code !== "string") throw new Error(`${name} (code) needs a code string`);
			continue;
		}
		if (view.type === "table") {
			if (!Array.isArray(view.columns) || !Array.isArray(view.rows) || !view.rows.every(Array.isArray))
				throw new Error(`${name} (table) needs columns and rows arrays`);
			continue;
		}
		if (view.type !== "flow") throw new Error(`${name} has unknown type; use flow, code, or table`);
		if (!Array.isArray(view.nodes) || !Array.isArray(view.edges))
			throw new Error(`${name} (flow) needs nodes and edges arrays`);
		const ids = new Set(view.nodes.map((node) => node.id));
		if (ids.size !== view.nodes.length) throw new Error(`flow "${view.title}" has duplicate node ids`);
		const bad = view.edges.find((edge) => !ids.has(edge.from) || !ids.has(edge.to));
		if (bad) throw new Error(`flow "${view.title}" has an edge ${bad.from} -> ${bad.to} to an unknown node`);
	}
	return recap;
}

export function escapeHtml(value: unknown): string {
	return String(value ?? "")
		.replaceAll("&", "&amp;")
		.replaceAll("<", "&lt;")
		.replaceAll(">", "&gt;")
		.replaceAll('"', "&quot;")
		.replaceAll("'", "&#39;");
}

const esc = escapeHtml;

function truncate(text: string, max: number): string {
	return text.length > max ? `${text.slice(0, max - 1)}…` : text;
}

function diffLines(code: string): string {
	return code
		.replace(/\n$/, "")
		.split("\n")
		.map((line) => {
			const kind = line.startsWith("@@")
				? "hunk"
				: line.startsWith("+") && !line.startsWith("+++")
					? "add"
					: line.startsWith("-") && !line.startsWith("---")
						? "del"
						: "ctx";
			return `<span class="ln ${kind}">${esc(line) || " "}</span>`;
		})
		.join("");
}

function codeBlock(code: string, language = ""): string {
	const isDiff = language === "diff" || /^(@@|[+-]\s)/m.test(code);
	const body = isDiff ? diffLines(code) : esc(code.replace(/\n$/, ""));
	return `<pre class="code${isDiff ? " diff" : ""}"><code>${body}</code></pre>`;
}

// Longest-path layering; cycles are capped so every node gets a finite layer.
export function layerNodes(view: FlowView): Map<string, number> {
	const layers = new Map(view.nodes.map((node) => [node.id, 0]));
	const cap = Math.max(view.nodes.length - 1, 0);
	for (let pass = 0; pass < view.nodes.length; pass++) {
		let moved = false;
		for (const edge of view.edges) {
			const next = Math.min((layers.get(edge.from) ?? 0) + 1, cap);
			if (edge.from !== edge.to && next > (layers.get(edge.to) ?? 0)) {
				layers.set(edge.to, next);
				moved = true;
			}
		}
		if (!moved) break;
	}
	return layers;
}

const NODE_W = 200;
const NODE_H = 54;
const GAP_MAIN = 64;
const GAP_CROSS = 18;

const LOOP = 30;

// Draws the loop in the main-axis gap after the node, where no other node sits.
function selfLoop(p: { x: number; y: number }, vertical: boolean, label?: string): string {
	const [sx, sy, ex, ey, cx1, cy1, cx2, cy2, lx, ly] = vertical
		? [
				p.x + NODE_W * 0.7,
				p.y + NODE_H,
				p.x + NODE_W * 0.9,
				p.y + NODE_H,
				p.x + NODE_W * 0.7,
				p.y + NODE_H + LOOP,
				p.x + NODE_W * 0.9,
				p.y + NODE_H + LOOP,
				p.x + NODE_W * 0.8,
				p.y + NODE_H + LOOP + 10,
			]
		: [
				p.x + NODE_W,
				p.y + 10,
				p.x + NODE_W,
				p.y + 26,
				p.x + NODE_W + LOOP,
				p.y + 10,
				p.x + NODE_W + LOOP,
				p.y + 26,
				p.x + NODE_W + LOOP / 2,
				p.y + 4,
			];
	const text = label
		? `<text class="edge-label" x="${lx}" y="${ly}" text-anchor="middle">${esc(truncate(label, 24))}</text>`
		: "";
	return `<path class="edge" d="M${sx} ${sy} C${cx1} ${cy1} ${cx2} ${cy2} ${ex} ${ey}" marker-end="url(#arrow)"/>${text}`;
}

function flowSvg(view: FlowView): string {
	const layers = layerNodes(view);
	const depth = Math.max(0, ...layers.values()) + 1;
	const vertical = depth > 3;
	const slots: string[][] = Array.from({ length: depth }, () => []);
	for (const node of view.nodes) slots[layers.get(node.id) ?? 0]?.push(node.id);
	const breadth = Math.max(...slots.map((slot) => slot.length));

	const pos = new Map<string, { x: number; y: number }>();
	slots.forEach((slot, layer) => {
		const offset = ((breadth - slot.length) * (vertical ? NODE_W + GAP_CROSS : NODE_H + GAP_CROSS)) / 2;
		slot.forEach((id, index) => {
			const main = layer * ((vertical ? NODE_H : NODE_W) + GAP_MAIN);
			const cross = offset + index * ((vertical ? NODE_W : NODE_H) + GAP_CROSS);
			pos.set(id, vertical ? { x: cross, y: main } : { x: main, y: cross });
		});
	});

	const width = vertical ? breadth * (NODE_W + GAP_CROSS) - GAP_CROSS : depth * (NODE_W + GAP_MAIN) - GAP_MAIN;
	const height = vertical ? depth * (NODE_H + GAP_MAIN) - GAP_MAIN : breadth * (NODE_H + GAP_CROSS) - GAP_CROSS;

	const edges = view.edges
		.map((edge) => {
			const a = pos.get(edge.from);
			const b = pos.get(edge.to);
			if (!a || !b) return "";
			if (edge.from === edge.to) return selfLoop(a, vertical, edge.label);
			const [x1, y1, x2, y2] = vertical
				? [a.x + NODE_W / 2, a.y + NODE_H, b.x + NODE_W / 2, b.y]
				: [a.x + NODE_W, a.y + NODE_H / 2, b.x, b.y + NODE_H / 2];
			const backwards = vertical ? y2 <= y1 : x2 <= x1;
			const path = backwards
				? `M${x1} ${y1} C${x1 + 40} ${y1 + 40} ${x2 - 40} ${y2 + 40} ${x2} ${y2}`
				: `M${x1} ${y1} L${x2} ${y2}`;
			const label = edge.label
				? `<text class="edge-label" x="${(x1 + x2) / 2}" y="${(y1 + y2) / 2 - 6}" text-anchor="middle">${esc(truncate(edge.label, 24))}</text>`
				: "";
			return `<path class="edge" d="${path}" marker-end="url(#arrow)"/>${label}`;
		})
		.join("");

	const nodes = view.nodes
		.map((node) => {
			const p = pos.get(node.id) ?? { x: 0, y: 0 };
			const change = node.change ? ` ${node.change}` : "";
			const detail = node.detail
				? `<text class="node-detail" x="${p.x + 10}" y="${p.y + 38}">${esc(truncate(node.detail, 28))}</text>`
				: "";
			const tooltip = [node.label, node.detail, node.change].filter(Boolean).join(" · ");
			return `<g class="node${change}"><title>${esc(tooltip)}</title><rect x="${p.x}" y="${p.y}" width="${NODE_W}" height="${NODE_H}" rx="6"/><text class="node-label" x="${p.x + 10}" y="${p.y + (node.detail ? 21 : 32)}">${esc(truncate(node.label, 25))}</text>${detail}</g>`;
		})
		.join("");

	const pad = view.edges.some((edge) => edge.from === edge.to) ? LOOP + 14 : 4;
	return `<svg class="flow" viewBox="${-pad} ${-pad} ${width + pad * 2} ${height + pad * 2}" width="${width + pad * 2}" role="img" aria-label="${esc(view.title)}"><defs><marker id="arrow" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0L10 5L0 10z" class="arrowhead"/></marker></defs>${edges}${nodes}</svg>`;
}

function viewHtml(view: RecapView): string {
	const caption = view.caption ? `<p class="muted">${esc(view.caption)}</p>` : "";
	let body: string;
	if (view.type === "flow") {
		const legend = view.nodes.some((node) => node.change)
			? `<p class="legend"><span class="key added">new</span><span class="key changed">changed</span><span class="key removed">removed</span></p>`
			: "";
		body = `<div class="scroll">${flowSvg(view)}</div>${legend}`;
	} else if (view.type === "table") {
		const head = view.columns.map((column) => `<th>${esc(column)}</th>`).join("");
		const rows = view.rows.map((row) => `<tr>${row.map((cell) => `<td>${esc(cell)}</td>`).join("")}</tr>`).join("");
		body = `<div class="scroll"><table><thead><tr>${head}</tr></thead><tbody>${rows}</tbody></table></div>`;
	} else {
		body = codeBlock(view.code, view.language);
	}
	return `<figure><h3>${esc(view.title)}</h3>${caption}${body}</figure>`;
}

// GitHub anchors each file in a PR's Files tab as #diff-<sha256 of the path>.
function githubFileUrl(recap: Recap, file: string): string {
	if (recap.source.kind !== "pr" || !recap.source.url) return "";
	return `${recap.source.url.replace(/\/+$/, "")}/files#diff-${createHash("sha256").update(file).digest("hex")}`;
}

function changesButton(file: string): string {
	return `<button hidden data-amp-action="changes" data-amp-file="${esc(file)}">View changes</button>`;
}

function fileRef(recap: Recap, file: string): string {
	if (recap.source.inWorkspace) return changesButton(file);
	const url = githubFileUrl(recap, file);
	return url ? `<a class="small" href="${esc(url)}">Open on GitHub</a>` : "";
}

function fileMap(recap: Recap): string {
	const maxChurn = Math.max(1, ...recap.files.map((file) => file.additions + file.deletions));
	const groups = new Map<string, RecapFile[]>();
	for (const file of recap.files) {
		const dir = file.path.slice(0, file.path.lastIndexOf("/") + 1) || "repository root";
		groups.set(dir, [...(groups.get(dir) ?? []), file]);
	}
	const rows = [...groups.entries()]
		.map(([dir, files]) => {
			const items = files
				.map((file) => {
					const addW = (file.additions / maxChurn) * 100;
					const delW = (file.deletions / maxChurn) * 100;
					const summary = file.summary ? `<div class="muted">${esc(file.summary)}</div>` : "";
					const base = `<b>${esc(file.path.slice(file.path.lastIndexOf("/") + 1))}</b>`;
					const url = recap.source.inWorkspace ? "" : githubFileUrl(recap, file.path);
					const name = url ? `<a href="${esc(url)}">${base}</a>` : base;
					const button = recap.source.inWorkspace ? ` ${changesButton(file.path)}` : "";
					return `<li><div class="file-row"><span class="status ${esc(file.status)}">${esc(file.status)}</span><span class="path">${name}${button}</span><span class="churn"><span class="plus">+${file.additions}</span> <span class="minus">−${file.deletions}</span></span></div><div class="bar"><span class="bar-add" style="width:${addW.toFixed(1)}%"></span><span class="bar-del" style="width:${delW.toFixed(1)}%"></span></div>${summary}</li>`;
				})
				.join("");
			return `<li class="group"><div class="dir">${esc(dir)}</div><ul>${items}</ul></li>`;
		})
		.join("");
	return `<ul class="files">${rows}</ul>`;
}

function section(id: string, title: string, body: string): string {
	return body ? `<section id="${id}"><h2>${esc(title)}</h2>${body}</section>` : "";
}

const STYLE = `
:root {
	color-scheme: light dark;
	--bg: light-dark(#ffffff, #161616);
	--soft: light-dark(#f4f4f3, #222222);
	--text: light-dark(#1c1c1b, #ededec);
	--muted: light-dark(#62625f, #a5a5a1);
	--line: light-dark(#dededb, #383836);
	--accent: light-dark(#1f5fbf, #8ab4f8);
	--alert: light-dark(#b3261e, #f2a29b);
	--context: light-dark(#a9a9a5, #6a6a66);
	--add: light-dark(#1a7f37, #7ee2a0);
	--add-bg: light-dark(#e6f4ea, #18301f);
	--del-bg: light-dark(#fbe9e7, #3a1d1b);
	--warn: light-dark(#8a5a00, #f0c674);
}
* { box-sizing: border-box; }
body { margin: 0; background: var(--bg); color: var(--text); font: 14px/1.55 system-ui, sans-serif; }
main { max-width: 52rem; margin: 0 auto; padding: 1.5rem 1.25rem 4rem; }
h1 { font-size: 1.25rem; line-height: 1.3; margin: 0.25rem 0 0.5rem; text-wrap: balance; }
h2 { font-size: 1rem; line-height: 1.4; margin: 0 0 0.5rem; }
h3 { font-size: 0.875rem; margin: 0 0 0.25rem; }
h1, h2, h3, b, strong { font-weight: 600; }
p { margin: 0 0 0.75rem; max-width: 70ch; }
.muted, small, .small { font-size: 0.8125rem; color: var(--muted); }
a, a.small { color: var(--accent); }
button { font: inherit; color: inherit; min-height: 1.75rem; padding: 0.15rem 0.625rem; border: 1px solid var(--line); border-radius: 0.375rem; background: var(--bg); font-size: 0.8125rem; font-weight: 500; cursor: pointer; }
:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
nav { position: sticky; top: 0; background: var(--bg); border-bottom: 1px solid var(--line); padding: 0.5rem 1.25rem; display: flex; gap: 1rem; overflow-x: auto; white-space: nowrap; font-size: 0.8125rem; z-index: 1; }
nav a { text-decoration: none; }
section { padding: 1.25rem 0; border-top: 1px solid var(--line); }
.meta { display: flex; flex-wrap: wrap; gap: 0.25rem 0.75rem; align-items: center; }
.stats { display: flex; flex-wrap: wrap; gap: 0.5rem 1.25rem; margin: 0.75rem 0; }
.stats b { font-size: 1.125rem; }
.risk { font-weight: 600; }
.risk.high { color: var(--alert); }
.risk.medium { color: var(--warn); }
ol, ul { margin: 0; padding-left: 1.25rem; }
li { margin: 0.25rem 0; }
.order li { margin-bottom: 0.5rem; }
.order code, .notes code { font-size: 0.8125rem; }
.notes li .kind { font-weight: 600; text-transform: capitalize; }
.notes .warning .kind, .notes .migration .kind, .notes .compatibility .kind { color: var(--alert); }
figure { margin: 0 0 1.5rem; }
.scroll { overflow-x: auto; }
.flow { max-width: 100%; height: auto; display: block; }
.flow .node rect { fill: var(--soft); stroke: var(--line); }
.flow .node.added rect, .flow .node.changed rect { stroke: var(--accent); stroke-width: 2; }
.flow .node.added rect { fill: light-dark(#eaf1fb, #1d2a3d); }
.flow .node.removed rect { stroke: var(--context); stroke-dasharray: 4 3; fill: none; }
.flow .node.removed .node-label { text-decoration: line-through; fill: var(--muted); }
.flow .node-label { font-size: 13px; font-weight: 600; fill: var(--text); }
.flow .node-detail, .flow .edge-label { font-size: 11px; fill: var(--muted); }
.flow .edge-label { paint-order: stroke; stroke: var(--bg); stroke-width: 4px; stroke-linejoin: round; }
.flow .edge { fill: none; stroke: var(--muted); stroke-width: 1.5; }
.flow .arrowhead { fill: var(--muted); }
.legend { display: flex; gap: 0.75rem; font-size: 0.8125rem; color: var(--muted); margin-top: 0.25rem; }
.key::before { content: ""; display: inline-block; width: 0.75rem; height: 0.75rem; margin-right: 0.3rem; vertical-align: -0.1rem; border-radius: 2px; border: 2px solid var(--accent); }
.key.added::before { background: light-dark(#eaf1fb, #1d2a3d); }
.key.removed::before { border: 2px dashed var(--context); }
pre.code { background: var(--soft); border-radius: 0.375rem; padding: 0.625rem 0; overflow-x: auto; font: 12.5px/1.5 ui-monospace, SFMono-Regular, Menlo, monospace; margin: 0.25rem 0 0; }
pre.code code { display: block; padding: 0 0.75rem; min-width: max-content; }
pre.diff code { padding: 0; }
.ln { display: block; padding: 0 0.75rem; white-space: pre; }
.ln.add { background: var(--add-bg); }
.ln.del { background: var(--del-bg); }
.ln.hunk { color: var(--muted); }
table { border-collapse: collapse; width: 100%; font-size: 0.8125rem; }
th, td { text-align: left; padding: 0.35rem 0.6rem; border-bottom: 1px solid var(--line); vertical-align: top; }
th { color: var(--muted); font-weight: 600; }
.files, .files ul { list-style: none; padding: 0; }
.files .group { margin-bottom: 0.75rem; }
.dir { font-size: 0.8125rem; color: var(--muted); font-family: ui-monospace, Menlo, monospace; }
.file-row { display: flex; gap: 0.5rem; align-items: baseline; }
.path { flex: 1; min-width: 0; overflow-wrap: anywhere; font-family: ui-monospace, Menlo, monospace; font-size: 0.8125rem; }
.status { font-size: 0.75rem; color: var(--muted); width: 4.5rem; flex: none; }
.status.added { color: var(--add); }
.status.deleted { color: var(--alert); }
.churn { font-size: 0.8125rem; flex: none; font-variant-numeric: tabular-nums; }
.plus { color: var(--add); }
.minus { color: var(--alert); }
.bar { display: flex; height: 3px; margin: 0.2rem 0 0 5rem; }
.files li > .muted { margin-left: 5rem; }
.bar-add { background: var(--add); }
.bar-del { background: var(--alert); }
.excerpt { margin-bottom: 1.5rem; }
.excerpt-head { display: flex; gap: 0.5rem; align-items: center; justify-content: space-between; flex-wrap: wrap; }
.checks .fail { color: var(--alert); font-weight: 600; }
.checks .not-run { color: var(--warn); }
.questions li { display: flex; gap: 0.5rem; align-items: baseline; justify-content: space-between; }
@media (pointer: coarse) { body { font-size: 15px; } button { min-height: 2.75rem; } }
`;

export function renderRecap(input: unknown): string {
	const recap = validateRecap(input);
	const { source, risk } = recap;
	const additions = recap.files.reduce((sum, file) => sum + file.additions, 0);
	const deletions = recap.files.reduce((sum, file) => sum + file.deletions, 0);

	const sourceLabel = source.url ? `<a href="${esc(source.url)}">${esc(source.label)}</a>` : esc(source.label);
	const range =
		source.base || source.head
			? `<span class="muted">${esc(source.base ?? "?")} ← ${esc(source.head ?? "?")}</span>`
			: "";

	const order = recap.reviewOrder.length
		? `<ol class="order">${recap.reviewOrder
				.map(
					(step) =>
						`<li><code>${esc(step.file)}</code> ${fileRef(recap, step.file)}<div class="muted">${esc(step.reason)}</div></li>`,
				)
				.join("")}</ol>`
		: "";

	const notes = recap.notes?.length
		? `<ul class="notes">${recap.notes
				.map(
					(note) =>
						`<li class="${esc(note.kind)}"><span class="kind">${esc(note.kind)}:</span> ${esc(note.text)}${note.file ? ` <code>${esc(note.file)}</code>` : ""}</li>`,
				)
				.join("")}</ul>`
		: `<p class="muted">Nothing unusual to watch for.</p>`;

	const views = (recap.views ?? []).map(viewHtml).join("");

	const excerpts = (recap.excerpts ?? [])
		.map(
			(excerpt) =>
				`<div class="excerpt"><div class="excerpt-head"><code>${esc(excerpt.file)}</code>${fileRef(recap, excerpt.file)}</div><p>${esc(excerpt.why)}</p>${codeBlock(excerpt.diff, "diff")}</div>`,
		)
		.join("");

	const checks = recap.checks?.length
		? `<table class="checks"><thead><tr><th>Check</th><th>Result</th></tr></thead><tbody>${recap.checks
				.map(
					(check) =>
						`<tr><td><code>${esc(check.command)}</code></td><td class="${esc(check.result.replace(" ", "-"))}">${esc(check.result)}</td></tr>`,
				)
				.join("")}</tbody></table>`
		: "";

	const questions = recap.questions?.length
		? `<ul class="questions">${recap.questions
				.map(
					(question) =>
						`<li><span>${esc(question)}</span><button hidden data-amp-action="send" data-amp-message="${esc(question)}">Ask</button></li>`,
				)
				.join("")}</ul>`
		: "";

	const navItems: [string, string, boolean][] = [
		["summary", "Summary", true],
		["outline", "Outline", Boolean(views)],
		["files", "Files", true],
		["excerpts", "Key diffs", Boolean(excerpts)],
		["checks", "Checks", Boolean(checks)],
		["ask", "Ask", true],
	];
	const nav = navItems
		.filter(([, , show]) => show)
		.map(([id, label]) => `<a href="#${id}">${label}</a>`)
		.join("");

	return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(recap.title)}</title>
<style>${STYLE}</style>
</head>
<body>
<nav aria-label="Sections">${nav}</nav>
<main>
<header id="summary">
<div class="meta small">${sourceLabel}${range}<span class="risk ${risk.level}">${esc(risk.level)} risk</span></div>
<h1>${esc(recap.takeaway)}</h1>
<p><b>Why:</b> ${esc(recap.why)}</p>
<div class="stats"><span><b>${recap.files.length}</b> files</span><span class="plus"><b>+${additions}</b></span><span class="minus"><b>−${deletions}</b></span><span class="risk ${risk.level}">${esc(risk.reason)}</span></div>
</header>
${section("start", "Review in this order", order)}
${section("notes", "Watch for", notes)}
${section("outline", "Change outline", views)}
${section("files", `Files changed (${recap.files.length})`, fileMap(recap))}
${section("excerpts", "Key diffs", excerpts)}
${section("checks", "Checks", checks)}
<section id="ask"><h2>Ask about this change</h2>${questions}<amp-composer placeholder="Ask about ${esc(truncate(recap.title, 60))}…"></amp-composer><p class="small">${esc(recap.title)}</p></section>
</main>
</body>
</html>
`;
}
