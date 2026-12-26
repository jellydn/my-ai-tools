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
		expect(remote).toContain('href="https://github.com/acme/shop/pull/42/files"');

		const local = renderRecap(recap({ source: { kind: "local", label: "feat vs main", inWorkspace: true } }));
		expect(local).toContain('data-amp-action="changes" data-amp-file="src/checkout.ts"');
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
	test("rejects a flow edge to a missing node", () => {
		expect(() => validateRecap(recap({ views: [flow(["a"], [["a", "ghost"]])] }))).toThrow(/a -> ghost/);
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
