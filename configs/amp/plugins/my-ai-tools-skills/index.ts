import type { PluginAPI } from "@ampcode/plugin";

export const description =
	"Exposes every my-ai-tools workflow as an Amp skill, including code review, planning, documentation, testing, and security workflows.";

const SKILLS = [
	"accountable-engineering",
	"adr",
	"babysit-pr",
	"blindspot-pass",
	"capability-experiments",
	"code-quality-review",
	"code-review",
	"codebase-wiki",
	"codemap",
	"commit-atomic",
	"context-discovery",
	"cost-review",
	"diagnosing-bugs",
	"doc-search",
	"docs-update",
	"draft-pull-request",
	"fresh-context-review",
	"git-context",
	"handoffs",
	"implement-spec",
	"implementation-logger",
	"llm-wiki",
	"mac-disk-cleanup",
	"openmausbot-setup",
	"orchestrating-fusion",
	"pickup",
	"plannotator-setup-goal",
	"portless-local",
	"pr",
	"pr-review",
	"prd",
	"qmd-knowledge",
	"quiz-me",
	"ralph",
	"retro",
	"security-audit",
	"slop",
	"spec-interview",
	"tdd",
	"tmux",
	"visual-pr",
] as const;

export default async function myAiToolsSkills(amp: PluginAPI) {
	for (const skill of SKILLS) {
		await amp.registerSkill({ path: `skills/${skill}` });
	}
}
