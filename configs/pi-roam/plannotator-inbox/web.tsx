// The Inbox tools on the page: the kind's Settings part (one row per tool switch) and its texts.
import { defineFacet, Translations } from "@earendil-works/pi-roam/v1";
import { CheckRow, InboxIcon } from "@earendil-works/pi-roam/v1/web";
import { switchesPage } from "@earendil-works/pi-roam/v1/web/harness";
import { INBOX_SWITCHES, InboxToolsKind } from "./contract.ts";
import { messages } from "./messages.ts";

export default defineFacet((_host, self) => {
	self.contribute(Translations, messages.translations);
	switchesPage(self, InboxToolsKind, {
		makeRow: CheckRow,
		title: messages.message("kindTitle"),
		icon: InboxIcon,
		switches: INBOX_SWITCHES,
		note: messages.message("toolsNote"),
		hiddenLine: messages.message("toolsHidden"),
		labels: {
			send: { label: messages.message("toolSend") },
			read: { label: messages.message("toolRead") },
			search: { label: messages.message("toolSearch") },
			resolve: { label: messages.message("toolResolve") },
			plans: { label: messages.message("toolPlans") },
		},
	});
});
