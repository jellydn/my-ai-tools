// What the plugin's own facets share: the Inbox object on the server that the agents' tools call. Not in the contract:
// only this plugin's worker holds it.
import { method, obj, oneOf, opt, Server, SessionId, str, unknown } from "@earendil-works/pi-roam/v1";
import { inboxPlugin } from "./plugin.ts";

/** A plan's states, as `plannotator inbox plans list --state` takes them. */
export const PlanState = oneOf("open", "started", "sent_back", "superseded");

/** The Inbox on the Pi Roam machine, for a session's agents; each call runs the Plannotator CLI once. */
export const Inbox = inboxPlugin.remote("inbox", {
	version: 1,
	params: {},
	hostAddress: () => Server(),
	admission: obj({ session: SessionId }),
	state: {},
	methods: {
		/** One Inbox action with its fields, as `plannotator inbox --help` documents them; answers Plannotator's JSON. */
		call: method(
			obj({ action: oneOf("send_message", "read_thread", "search", "resolve_message"), fields: unknown() }),
			unknown(),
		),
		/** The plans agents sent and the person's verdicts. */
		plans: method(
			obj({ plan: opt(str()), thread: opt(str()), project: opt(str()), state: opt(PlanState) }),
			unknown(),
		),
	},
});
