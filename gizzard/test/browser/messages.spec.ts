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
  jsNotReady,
  noCommands,
  noElement,
  noHydrationScript,
  notInLiveView,
  notJson,
  notWired,
  pushFailed,
  refusedLink,
  removedIsland,
  serverOnly,
  staleBundle,
  staleServer,
  targetCount,
  unkeyedRows,
  unknownIsland,
} from "../../assets/diagnostics";

const digests = { host: '<.cart id="cart">', server: "AB12", bundle: "CD34" };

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
    'gizzard GZ403: <.cart id="cart"> was not started: the browser bundle was built from other declarations (server AB12, bundle CD34). Rebuild the assets.',
  );
  expect(staleServer(digests)).toBe(
    'gizzard GZ403: <.cart id="cart"> stopped updating: the server now sends other declarations than the browser bundle was built from (server AB12, bundle CD34). Reload the page.',
  );
  expect(didNotLoad('<.cart id="cart">')).toBe('gizzard GZ404: <.cart id="cart"> did not load');
  expect(didNotStart('<.cart id="cart">')).toBe('gizzard GZ404: <.cart id="cart"> did not start');
  expect(unknownIsland("cart")).toBe(
    'gizzard GZ404: no island named "cart" in the registry. Declare it with solid :cart and rebuild the assets.',
  );
  expect(failed('<.cart id="cart">')).toBe('gizzard GZ405: <.cart id="cart"> failed');
  expect(notJson('<.cart id="cart">', "data-p-items")).toBe(
    'gizzard GZ406: <.cart id="cart"> kept the last value of data-p-items, which is not JSON',
  );
  expect(unkeyedRows('<.cart id="cart">', "items", "id")).toBe(
    'gizzard GZ407: rows of prop `items` of <.cart id="cart"> have no "id" field, so they are matched by position. Name the field that identifies a row with key:.',
  );
  expect(couldNotStart).toBe("gizzard GZ408: could not start");
  expect(serverOnly).toBe(
    "gizzard GZ409: render() runs only in the server bundle. Build it with the gizzard/vite plugin.",
  );
  expect(noElement).toBe(
    "gizzard GZ409: useLive().el is not available during server rendering. Read it in an effect or an event handler.",
  );
  expect(noCommands).toBe(
    "gizzard GZ409: useLive().js() is not available during server rendering. Call it in an effect or an event handler.",
  );
});

test("the diagnostics of events and links", () => {
  const host = '<.cart id="cart">';
  expect(notInLiveView(host, "remove_item")).toBe(
    'gizzard GZ410: <.cart id="cart"> is not inside a LiveView, so "remove_item" cannot be pushed. Render it from a LiveView, or from a sticky one in the layout.',
  );
  expect(pushFailed(host, "remove_item", "push timeout")).toBe(
    'gizzard GZ411: <.cart id="cart"> got no reply to "remove_item": push timeout. The server may or may not have handled it. Show the user that it was not confirmed, and let them try again once useLive().connected() is true.',
  );
  expect(targetCount(host, "remove_item", ".list", 2)).toBe(
    'gizzard GZ412: <.cart id="cart"> pushed "remove_item" to ".list", which matched 2 targets, so there is no single reply. Give phx-target or pushEventTo a target that matches one element.',
  );
  expect(removedIsland(host, "remove_item")).toBe(
    'gizzard GZ413: <.cart id="cart"> was removed from the page, so "remove_item" was not pushed. Do not call an event after the island\'s cleanup has run.',
  );
  expect(notWired(host, "remove")).toBe(
    'gizzard GZ413: <.cart id="cart"> has no event name for on_remove, so nothing was pushed. Pass on_remove="event_name" where the island is called.',
  );
  expect(jsNotReady(host)).toBe(
    'gizzard GZ414: useLive().js() was called before LiveView mounted <.cart id="cart">. Call it from an event handler, once useLive().connected() is true.',
  );
  expect(refusedLink(host, "navigate", "mailto:")).toBe(
    'gizzard GZ415: <.cart id="cart"> gave <Link navigate> a URL that starts with "mailto:", which <.link navigate> refuses too, so the link leads nowhere. Give it a path or an https: URL.',
  );
});
