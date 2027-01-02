// The plugin's texts people read: its tools kind's title and Settings rows.
import { inboxPlugin } from "./plugin.ts";

export const messages = inboxPlugin.messages({
	en: {
		kindTitle: "Plannotator Inbox",
		toolsNote:
			"Agents leave messages, questions and plans in your Plannotator Inbox on this computer, and read your answers.",
		toolsHidden: "Disabled here: agents here and below get no Plannotator Inbox tools.",
		toolSend: "Send messages and questions",
		toolRead: "Read threads and replies",
		toolSearch: "Search messages",
		toolResolve: "Move finished threads to Done",
		toolPlans: "List plans and your verdicts",
	},
});
