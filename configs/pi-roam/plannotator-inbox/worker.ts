// The Inbox tools on a session's worker: each while its switch is on, in the kind's namespace, with the kind's own
// make, config and switch beside them.
import { defineFacet } from "@earendil-works/pi-roam/v1";
import { switchedTools, switchesTools } from "@earendil-works/pi-roam/v1/worker/harness";
import { INBOX_SWITCHES, InboxToolsKind } from "./contract.ts";
import { INBOX_DESCRIPTION, INBOX_INSTRUCTIONS, inboxTools } from "./inbox-tools.ts";

export default defineFacet((_host, self) => {
	switchedTools(self, InboxToolsKind, inboxTools());
	switchesTools(self, InboxToolsKind, {
		description: INBOX_DESCRIPTION,
		instructions: INBOX_INSTRUCTIONS,
		names: INBOX_SWITCHES,
		seed: "Plannotator Inbox",
	});
});
