// The Inbox tools on the server: the tool switches (the harness's), and `Inbox`, which runs the Plannotator CLI for a
// session's agents. Each message is filed under the Roam session, so a thread stays with the session that wrote it.
import { allow, constant, defineFacet, deny, type PiRoamPrincipal } from "@earendil-works/pi-roam/v1";
import { switchesValue } from "@earendil-works/pi-roam/v1/harness";
import { serveToolSwitches } from "@earendil-works/pi-roam/v1/server/harness";
import { INBOX_SWITCHES, InboxToolsKind } from "./contract.ts";
import { Inbox } from "./own.ts";
import { callArgs, plansArgs, runPlannotator } from "./plannotator.ts";
import { inboxPlugin } from "./plugin.ts";

const InboxSwitches = inboxPlugin.thingValue(InboxToolsKind, "switches", switchesValue(INBOX_SWITCHES));

export default defineFacet((host) => {
	serveToolSwitches(host, InboxToolsKind, INBOX_SWITCHES, InboxSwitches);
	host.serve(
		Inbox,
		(_params, _principal, { session }) => ({
			call: async ({ action, fields }) => runPlannotator(callArgs(action, session), JSON.stringify(fields)),
			plans: async (query) => runPlannotator(plansArgs(query)),
		}),
		{ admit: workerOnly },
	);
});

/** Admits a session's worker with its session; anyone else is denied: the Inbox tools are the agents'. */
function workerOnly(_params: object, principal: PiRoamPrincipal) {
	return constant(
		principal.kind === "worker" ? allow({ session: principal.session }) : deny("inbox: a session's agents only"),
	);
}
