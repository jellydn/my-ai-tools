// The Inbox tools kind (`jellydn.inbox.tools`): whether a session's agents get the Plannotator Inbox tools, one switch
// each. Seeded in Pi, so every session has them unless a place hides it. Data only: every facet imports it.
import { toolSwitches } from "@earendil-works/pi-roam/v1/harness";
import { inboxPlugin } from "./plugin.ts";

export { messages } from "./messages.ts";

/** The tools' switches, in the order Settings shows them; each is the last part of its tool's name. */
export const INBOX_SWITCHES = ["send", "read", "search", "resolve", "plans"] as const;

/** The Inbox tools: one switch per tool. */
export const InboxToolsKind = inboxPlugin.thing("tools", toolSwitches(INBOX_SWITCHES, "Plannotator Inbox"));
