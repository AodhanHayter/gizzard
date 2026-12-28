// The text of every diagnostic of the client runtime, each with its stable code. docs/codes.md lists them.

export const chunkSlow = (name: string, ms: number): string =>
  `gizzard GZ401: the chunk for ${name} took over ${ms} ms to load. Its islands start when it arrives.`;

export const chunkFailed = (name: string): string =>
  `gizzard GZ401: the chunk for ${name} did not load, so its islands stay as the server sent them. Reload the page.`;

export const noHydrationScript =
  "gizzard GZ402: the server rendered islands, but the hydration script did not run, so they render again in the browser. If a Content-Security-Policy blocked the script, give the plug its nonce: plug Gizzard.SSR, nonce: :csp_nonce";

interface Digests {
  readonly host: string;
  readonly server: string | undefined;
  readonly bundle: string;
}

export const staleBundle = ({ host, server, bundle }: Digests): string =>
  `gizzard GZ403: ${host} was not started: the browser bundle was built from other declarations (server ${server}, bundle ${bundle}). Rebuild the assets.`;

export const staleServer = ({ host, server, bundle }: Digests): string =>
  `gizzard GZ403: ${host} stopped updating: the server now sends other declarations than the browser bundle was built from (server ${server}, bundle ${bundle}). Reload the page.`;

export const staleServerBundle = ({ host, server, bundle }: Digests): string =>
  `gizzard GZ403: ${host} was not rendered on the server: the server bundle was built from other declarations (server ${server}, bundle ${bundle}). Build the assets again.`;

export const didNotLoad = (host: string): string => `gizzard GZ404: ${host} did not load`;

export const didNotStart = (host: string): string => `gizzard GZ404: ${host} did not start`;

export const failed = (host: string): string => `gizzard GZ405: ${host} failed`;

export const leftBehind = (host: string): string =>
  `gizzard GZ405: ${host} left work on the server that failed after nothing waited for it. No page is affected. Catch the error, or start the work in an effect. The error is your component's own:`;

export const leftBehindByModule =
  "gizzard GZ405: a module of the server bundle left work that failed after nothing waited for it. No page is affected. Catch the error. It is your application's own:";

export const abandoned = (error: string): string =>
  `Solid gave up this render: data that the component read cannot be sent to the browser, such as a function, a class instance, a symbol or a module. Return plain data from the async memo. ${error}`;

export const notJsonOnServer = (host: string, attribute: string): string =>
  `gizzard GZ406: ${host} was not rendered on the server: ${attribute} is not JSON`;

export const notJson = (host: string, attribute: string): string =>
  `gizzard GZ406: ${host} kept the last value of ${attribute}, which is not JSON`;

export const unkeyedRows = (host: string, prop: string, key: string): string =>
  `gizzard GZ407: rows of prop \`${prop}\` of ${host} have no "${key}" field, so they are matched by position. Name the field that identifies a row with key:.`;

export const couldNotStart = "gizzard GZ408: could not start";

export const serverOnly =
  "gizzard GZ409: render() runs only in the server bundle. Build it with the gizzard/vite plugin.";

export const noElement =
  "gizzard GZ409: useLive().el is not available during server rendering. Read it in an effect or an event handler.";

export const noEvents = (event: string): string =>
  `gizzard GZ409: the event "${event}" was sent while the server rendered the island. There is no LiveView then, so nothing can answer. Send it from an effect or an event handler, and pass what the first render needs as a prop.`;

export const notInLiveView = (host: string, event: string): string =>
  `gizzard GZ410: ${host} is not inside a LiveView, so "${event}" cannot be pushed. Render it from a LiveView, or from a sticky one in the layout.`;

export const pushFailed = (host: string, event: string, reason: string): string =>
  `gizzard GZ411: ${host} got no reply to "${event}": ${reason}. The server may or may not have handled it. Show the user that it was not confirmed, and let them try again once useLive().connected() is true.`;

export const targetCount = (host: string, event: string, target: string, count: number): string =>
  `gizzard GZ412: ${host} pushed "${event}" to "${target}", which matched ${count} targets, so there is no single reply. Give phx-target or pushEventTo a target that matches one element.`;

export const removedIsland = (host: string, event: string): string =>
  `gizzard GZ413: ${host} was removed from the page, so "${event}" was not pushed. Do not call an event after the island's cleanup has run.`;

export const notWired = (host: string, name: string): string =>
  `gizzard GZ413: ${host} has no event name for on_${name}, so nothing was pushed. Pass on_${name}="event_name" where the island is called.`;

export const jsNotReady = (host: string): string =>
  `gizzard GZ414: useLive().js() was called before LiveView mounted ${host}. Call it from an event handler, once useLive().connected() is true.`;

export const refusedLink = (host: string, kind: string, scheme: string): string =>
  `gizzard GZ415: ${host} gave <Link ${kind}> a URL that starts with ${JSON.stringify(scheme)}, which <.link ${kind}> refuses too, so the link leads nowhere. Give it a path or an https: URL.`;

export const slotTwice = (host: string, prop: string): string =>
  `gizzard GZ416: ${host} placed props.${prop} in two places. A slot is one element, so only one of them shows it. Render props.${prop} once.`;

export const streamedAlone = (host: string, container: string): string =>
  `gizzard GZ417: ${host} is a direct child of the stream container #${container}, but its form, slots and streams are rendered beside it, so LiveView counts and removes them apart from it. Put one element around each island, and give that element the DOM id of the row.`;

export const unknownField = (path: string, known: ReadonlyArray<string>): string =>
  `gizzard GZ418: "${path}" is not a field or a list of the form's declared shape. There are: ${known.join(", ")}. Declare it in the shape of the :form attribute, or correct the path.`;

export const noCarrier = (field: string): string =>
  `gizzard GZ419: set() was called for the field "${field}", but nothing in the page carries its value, so the form would not send it. Spread its hidden() on a <select> beside the control.`;

export const noCommands =
  "gizzard GZ409: useLive().js() is not available during server rendering. Call it in an effect or an event handler.";

export const unknownIsland = (name: string): string =>
  `gizzard GZ404: no island named "${name}" in the registry. Declare it with solid :${name} and rebuild the assets.`;
