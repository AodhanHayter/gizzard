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

export const didNotLoad = (host: string): string => `gizzard GZ404: ${host} did not load`;

export const didNotStart = (host: string): string => `gizzard GZ404: ${host} did not start`;

export const failed = (host: string): string => `gizzard GZ405: ${host} failed`;

export const notJson = (host: string, attribute: string): string =>
  `gizzard GZ406: ${host} kept the last value of ${attribute}, which is not JSON`;

export const unkeyedRows = (host: string, prop: string, key: string): string =>
  `gizzard GZ407: rows of prop \`${prop}\` of ${host} have no "${key}" field, so they are matched by position. Name the field that identifies a row with key:.`;

export const couldNotStart = "gizzard GZ408: could not start";

export const serverOnly =
  "gizzard GZ409: render() runs only in the server bundle. Build it with the gizzard/vite plugin.";

export const noElement =
  "gizzard GZ409: useLive().el is not available during server rendering. Read it in an effect or an event handler.";

export const unknownIsland = (name: string): string =>
  `gizzard GZ404: no island named "${name}" in the registry. Declare it with solid :${name} and rebuild the assets.`;
