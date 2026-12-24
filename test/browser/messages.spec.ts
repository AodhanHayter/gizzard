// The full text of every diagnostic of the client runtime, so that a change to one shows in a diff. No page is
// opened.
import { expect, test } from "@playwright/test";

import {
  chunkFailed,
  chunkSlow,
  couldNotStart,
  didNotLoad,
  didNotStart,
  failed,
  noElement,
  noHydrationScript,
  notJson,
  serverOnly,
  staleBundle,
  staleServer,
  unkeyedRows,
  unknownIsland,
} from "../../assets/diagnostics";

const digests = { host: '<cart id="cart">', server: "AB12", bundle: "CD34" };

test("the client's diagnostics", () => {
  expect(chunkSlow("cart", 5000)).toBe(
    "gizzard GZ401: the chunk for cart took over 5000 ms to load. Its islands start when it arrives.",
  );
  expect(chunkFailed("cart")).toBe(
    "gizzard GZ401: the chunk for cart did not load, so its islands stay as the server sent them. Reload the page.",
  );
  expect(noHydrationScript).toBe(
    "gizzard GZ402: the server rendered islands, but the hydration script did not run, so they render again in the browser. If a Content-Security-Policy blocked the script, give the plug its nonce: plug Gizzard.SSR, nonce: :csp_nonce",
  );
  expect(staleBundle(digests)).toBe(
    'gizzard GZ403: <cart id="cart"> was not started: the browser bundle was built from other declarations (server AB12, bundle CD34). Rebuild the assets.',
  );
  expect(staleServer(digests)).toBe(
    'gizzard GZ403: <cart id="cart"> stopped updating: the server now sends other declarations than the browser bundle was built from (server AB12, bundle CD34). Reload the page.',
  );
  expect(didNotLoad('<cart id="cart">')).toBe('gizzard GZ404: <cart id="cart"> did not load');
  expect(didNotStart('<cart id="cart">')).toBe('gizzard GZ404: <cart id="cart"> did not start');
  expect(unknownIsland("cart")).toBe(
    'gizzard GZ404: no island named "cart" in the registry. Declare it with solid :cart and rebuild the assets.',
  );
  expect(failed('<cart id="cart">')).toBe('gizzard GZ405: <cart id="cart"> failed');
  expect(notJson('<cart id="cart">', "data-p-items")).toBe(
    'gizzard GZ406: <cart id="cart"> kept the last value of data-p-items, which is not JSON',
  );
  expect(unkeyedRows('<cart id="cart">', "items", "id")).toBe(
    'gizzard GZ407: rows of prop `items` of <cart id="cart"> have no "id" field, so they are matched by position. Name the field that identifies a row with key:.',
  );
  expect(couldNotStart).toBe("gizzard GZ408: could not start");
  expect(serverOnly).toBe(
    "gizzard GZ409: render() runs only in the server bundle. Build it with the gizzard/vite plugin.",
  );
  expect(noElement).toBe(
    "gizzard GZ409: useLive().el is not available during server rendering. Read it in an effect or an event handler.",
  );
});
