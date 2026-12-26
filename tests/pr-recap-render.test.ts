import { describe, expect, test } from "bun:test";
import {
	type FlowView,
	layerNodes,
	type Recap,
	renderRecap,
	validateRecap,
} from "../configs/amp/plugins/pr-recap/render.ts";

function recap(overrides: Partial<Recap> = {}): Recap {
	return {
		title: "Retry checkout",
		takeaway: "Checkout retries failed payments once",
		why: "Card networks drop about 1% of first attempts.",
		source: { kind: "pr", label: "acme/shop#42", url: "https://github.com/acme/shop/pull/42" },
		risk: { level: "medium", reason: "touches payments" },
		reviewOrder: [{ file: "src/checkout.ts", reason: "entry point" }],
		files: [{ path: "src/checkout.ts", status: "modified", additions: 12, deletions: 3 }],
		...overrides,
	};
}

function flow(nodes: string[], edges: [string, string][]): FlowView {
	return {
		type: "flow",
		title: "f",
		nodes: nodes.map((id) => ({ id, label: id })),
		edges: edges.map(([from, to]) => ({ from, to })),
	};
}

describe("renderRecap", () => {
	test("escapes text and attribute values from the diff and the model", () => {
		const html = renderRecap(
			recap({
				takeaway: 'Stop <script>alert("x")</script>',
				questions: ['Why "retry" twice?'],
				excerpts: [{ file: "a.ts", why: "w", diff: "+ if (a < b && c) {}" }],
			}),
		);
		expect(html).not.toContain("<script>");
		expect(html).toContain("Stop &lt;script&gt;alert(&quot;x&quot;)&lt;/script&gt;");
		expect(html).toContain('data-amp-message="Why &quot;retry&quot; twice?"');
		expect(html).toContain("+ if (a &lt; b &amp;&amp; c) {}");
	});

	test("marks added and removed diff lines but not file headers", () => {
		const html = renderRecap(
			recap({ excerpts: [{ file: "a.ts", why: "w", diff: "--- a/a.ts\n+++ b/a.ts\n@@ -1 +1 @@\n-old\n+new\n same" }] }),
		);
		expect(html).toContain('<span class="ln ctx">--- a/a.ts</span>');
		expect(html).toContain('<span class="ln ctx">+++ b/a.ts</span>');
		expect(html).toContain('<span class="ln hunk">@@ -1 +1 @@</span>');
		expect(html).toContain('<span class="ln del">-old</span>');
		expect(html).toContain('<span class="ln add">+new</span>');
	});

	test("links files to Amp's Changes pane only for the thread's own checkout", () => {
		const remote = renderRecap(recap());
		expect(remote).not.toContain('data-amp-action="changes"');
		// GitHub's per-file anchor is sha256 of the path (computed with shasum).
		const fileUrl =
			"https://github.com/acme/shop/pull/42/files#diff-b65c63f8b3f860abb3206c55d8c01b1497cd2cf2497c8524ced4c5f5a5fae6d5";
		expect(remote).toContain(`<a class="small" href="${fileUrl}">Open on GitHub</a>`);
		expect(remote).toContain(`<a href="${fileUrl}"><b>checkout.ts</b></a>`);

		const slashed = renderRecap(recap({ source: { ...recap().source, url: "https://github.com/acme/shop/pull/42/" } }));
		expect(slashed).toContain(`href="${fileUrl}"`);
		expect(slashed).not.toContain("/42//files");

		const local = renderRecap(recap({ source: { kind: "local", label: "feat vs main", inWorkspace: true } }));
		expect(local).toContain('data-amp-action="changes" data-amp-file="src/checkout.ts"');
	});

	test("draws a self-edge as a labelled loop", () => {
		const view = flow(
			["start", "request", "done"],
			[
				["start", "request"],
				["request", "request"],
				["request", "done"],
			],
		);
		view.edges[1] = { from: "request", to: "request", label: "retry" };
		const html = renderRecap(recap({ views: [view] }));
		expect(html.match(/<path class="edge"/g)).toHaveLength(3);
		expect(html).toContain(">retry</text>");
	});

	test("sums churn across files", () => {
		const html = renderRecap(
			recap({
				files: [
					{ path: "a.ts", status: "added", additions: 30, deletions: 0 },
					{ path: "lib/b.ts", status: "modified", additions: 5, deletions: 7 },
				],
			}),
		);
		expect(html).toContain("<b>2</b> files");
		expect(html).toContain("<b>+35</b>");
		expect(html).toContain("<b>−7</b>");
	});
});

describe("validateRecap", () => {
	test("rejects bad flow node references", () => {
		expect(() => validateRecap(recap({ views: [flow(["a"], [["a", "ghost"]])] }))).toThrow(/a -> ghost/);
		expect(() => validateRecap(recap({ views: [flow(["a", "a"], [])] }))).toThrow(/duplicate node ids/);
	});

	test("rejects a non-http source URL but renders without one", () => {
		const url = "javascript:alert(1)";
		expect(() => validateRecap(recap({ source: { kind: "pr", label: "x", url } }))).toThrow(/http or https/);
		const html = renderRecap(recap({ source: { kind: "pr", label: "x", url: "" } }));
		expect(html).toContain('<div class="meta small">x');
		expect(html).not.toContain("Open on GitHub");
	});

	test("names the missing payload of each view type", () => {
		const bare = (type: "flow" | "code" | "table") => recap({ views: [{ type, title: "V" } as never] });
		expect(() => validateRecap(bare("flow"))).toThrow(/view "V" \(flow\) needs nodes and edges/);
		expect(() => validateRecap(bare("code"))).toThrow(/view "V" \(code\) needs a code string/);
		expect(() => validateRecap(bare("table"))).toThrow(/view "V" \(table\) needs columns and rows/);
	});

	test("rejects a recap with no changed files", () => {
		expect(() => validateRecap(recap({ files: [] }))).toThrow(/files/);
	});
});

describe("layerNodes", () => {
	test("places a node after its longest incoming path", () => {
		// a→d is a shortcut; d must still sit after c.
		const layers = layerNodes(
			flow(
				["a", "b", "c", "d"],
				[
					["a", "b"],
					["b", "c"],
					["c", "d"],
					["a", "d"],
				],
			),
		);
		expect(Object.fromEntries(layers)).toEqual({ a: 0, b: 1, c: 2, d: 3 });
	});

	test("terminates on cycles with bounded layers", () => {
		const layers = layerNodes(
			flow(
				["a", "b", "c"],
				[
					["a", "b"],
					["b", "c"],
					["c", "a"],
				],
			),
		);
		for (const layer of layers.values()) expect(layer).toBeLessThanOrEqual(2);
	});
});
