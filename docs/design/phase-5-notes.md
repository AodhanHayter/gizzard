# Phase 5 notes

Phase 5 built server rendering: `Gizzard.SSR`, a plug that fills the islands of a finished HTML response, the
`Gizzard.SSR.Adapter` behaviour with a pool of Node processes (`Gizzard.SSR.Node`) and a Vite development server
(`Gizzard.SSR.Vite`), and the server build and client start-up that they need. The test-only plug is gone: the
test application and the browser suite use the real plug and adapters. This file records the three spikes, where
the code differs from [core.md](core.md), what the design left open, what server rendering costs, what no test
covers and what phase 6 should watch.

`devenv shell -- mix test.all` passed with 335 Elixir tests and 624 browser tests, 208 in each of Chromium,
Firefox and WebKit, and lint and format. `GIZZARD_LIVE_VIEW=main` passed with the same counts against LiveView's
`main` at `a2024fb5` (`1.3.0-dev`).

## The three spikes

Each is kept as a test.

| Spike | Decision | Pinned by |
|---|---|---|
| **(a) Input beyond props** | The renderer is given the host's `data-*` attributes and the rows of each stream. It is **not** given slot content: it writes an empty `<gz-slot>`, and the plug copies the slot's template into it, byte for byte. **An island inside a slot is rendered too**, in that copy, when the island that owns the slot is | `ssr-choices.spec.ts`, "islands in a slot are server-rendered" |
| **(b) A failed chunk** | **One retry of the same URL, after 500 ms.** After that the island stays as the server sent it until the page is loaded again | `failed-chunk.spec.ts` |
| **(c) The renderer** | **`renderToStream`, awaited**, with Vite's client manifest | `ssr-choices.spec.ts`, "async data and lazy parts" |

**Spike D's premise about failed chunks no longer holds.** It found that Chromium 151 never asks again for a
failed module, so that only a changed URL could load it. Chromium 161, Firefox 162 and WebKit 27.2 all send a new
request for the same URL. So the retry needs no knowledge of the chunk's URL, which a registry's `load` function
does not give. What no retry mends: in WebKit, a chunk whose own static import failed stays failed
(`failed-chunk.spec.ts`, "a second import after one of its imports failed"). An older browser gets a second
attempt that fails like the first.

**What cannot be server-rendered:** islands added after the first response (live navigation, patches); islands in a
`<noscript>`, a `<template>` or a `<.portal>` of the application's own; a slot that the component does not place
on the server, such as one behind a false `<Show>` or in a Solid `<Portal>`, which stays in its template; an
island whose DOM id cannot be a render id; responses that are chunked, sent with `send_file` or compressed.

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 7.2, 8 | **The render id is the DOM id and a `~`**, on the server and in the browser, not the DOM id | Solid makes each hydration key and each key of serialized async data from the render id and a base-36 counter. With bare ids, an island `item-1` whose memo is one owner deeper than that of `item-10` wrote the same key, and `item-1` showed `item-10`'s data after its first re-render. `ssr-choices.spec.ts` fails without the `~` |
| 8 | Slot content is not part of the adapter's input | The server build cannot use it, and it is LiveView's HTML, which stays the page's own bytes |
| 8 | An answer also holds `preload`, the URLs of the chunks, and the server build reads them from the manifest that it holds. The plug reads no manifest | The manifest is inside the server bundle (`virtual:solid-manifest`), so there is one file to deploy, no path to configure and no mismatch between the two |
| 8 | An island whose `data-schema` differs from the server bundle's is not rendered (`GZ403`) | The browser would not start it, so its HTML would stay dead |
| 8 | Only an island whose DOM id consists of `a` to `z`, `A` to `Z`, digits, `-`, `_`, `:` and `.` is rendered (`GZ606`) | **Solid writes the render id into unquoted attributes and scripts without escaping it.** An id from user data such as `x><img onerror=...>` would be markup. A `~` would make two render ids alike |
| 8 | Only a host with a lowercase island name, an `id` and an empty `<div data-root></div>` is filled | Anything else is HTML of the application's own, and Gizzard did not write it |
| 8 | A missing nonce, when `nonce:` is given, sends the page without server rendering (`GZ610`) | The browser would refuse the scripts and render again |
| 3.4, 8 | `gizzard()`'s development endpoint also passes Vite's `server.origin` to the render, which gives it to lazy modules' URLs | With Vite on its own port, Solid's development manifest gives paths, the browser asked Phoenix for them, and every island with a `lazy` part was rendered again with a console error |
| 3.4 | The development endpoint refuses a request with an `Origin` header, another `Host` than `localhost`, or a remote address that is not this machine's | "Bound to localhost" has to hold against a page in the developer's own browser too |
| 3.1 | Gizzard is now an OTP application that starts the adapter's `child_spec/1` from the configuration | The design gives one configuration key and one plug line, so nothing else can start the pool |
| 3.1 | `Gizzard.SSR.Node` drives ports itself and does not use the `nodejs` package | It needs to kill a process over its budget, back off a bundle that fails at boot and report it once. In `nodejs` 3.1.4 (read, not run) a call over its time returns and the process stays in the pool, where a render in a loop times out every later one, and there is no backoff. It would add the package, `poolboy` and the surface of CVE-2026-33872, which loads modules by path, to save about 200 lines. The pool is one GenServer |
| 8 | A render that fails in the adapter for any reason but time is `GZ603`, logged once a minute. Each timeout is logged (`GZ602`) | A timeout names islands to fix; a down adapter is one fault seen by every page |
| 7.1 | `ready` waits for the retry, inside its 5 seconds | |
| 9.3 | New codes `GZ601` to `GZ610`, and `GZ403` also from the server build | See [codes.md](../codes.md) |

## Where the design was wrong or underspecified

- **Failed chunks (7.1).** Above.
- **The render id (7.2, 8).** Above. The design's listing passes `host.id`.
- **Solid's `lazy` defers hydration (7.1).** The manifest makes an island with a `lazy` part hydrate only after its
  chunk loads, outside the synchronous pass. The runtime's slot placement then moved LiveView's node out of the
  server's `<gz-slot>` before the component had claimed it, and the slot vanished. It now leaves a node alone that
  is inside the root while the component has no element for it (`ssr-choices.spec.ts`). `gz-ready` and `ready`
  do not wait for such a chunk.
- **Hydration does not overwrite the server's text (7.2).** Solid adopts a text node without setting it, so wrong
  data shows nothing until the next re-render. A test must change something to see it, as the `item-1` test does.
- **Async data is traced, not refetched (8).** On hydration Solid runs an async memo once, with `fetch` and
  `Promise` replaced by ones that never settle. Code before the first `await` runs in the browser.
- **A strict CSP needs `<meta property="csp-nonce">` as well.** Vite's preload helper adds `modulepreload` tags
  for a chunk's dependencies, and reads their nonce from that tag. Without it they are refused, and logged,
  although the islands still render. The design names only the plug's `nonce:`.
- **A failed preload is not final.** A `modulepreload` link that failed does not stop the later `import()`.
- **The server-rendered `<script>` of async data is inside `data-root`,** after the content, and hydration removes
  it. It is the reason the server build needs the nonce.

## Cost

Measured once, on an Apple M4 Max (16 cores, load about 3.5 from other work), Elixir 1.20.5, OTP 28, Node 24, with
[test/bench/ssr.exs](../../test/bench/ssr.exs). Two runs agreed within 10%.

**Plug overhead per response.** One request through the plug with `Plug.Test`, so no socket is in the time, in a
process of its own as a request has. The three ways alternate, 300 requests each after 30 of warm-up. Median, in
ms; the island is the test application's `counter`. "Find and splice" is the plug with an adapter that answers at
once, and "with Node" is the plug with the pool. Each run checked that the islands were filled. Without an adapter
a request took 0.003 to 0.008 ms.

| Page | 0 islands | 20 islands, find and splice | 20 islands, with Node |
|---|---|---|---|
| 10 KB | 0.03 | 0.30 | 0.69 |
| 100 KB | 0.11 | 1.2 | 1.6 |
| 1 MB | 1.1 | 9.9 to 10.7 | 10.3 to 11.0 |

At 1 MB, finding the islands is the limit: `LazyHTML.from_document` took 3.1 ms and building the tree another 2 ms
(median of 30, a 967 KB page), and the four scans for tags about 1 ms each. A page without islands stops after the
first scan. These times were not optimised. The spike's 5.1 ms at 1 MB queried the document in place, which does
not search templates.

**Render latency through the pool.** `Gizzard.SSR.Node.render/2` for one page's islands from 1, 8 and 64 callers at
once, on the default pool of 4 processes and budget of 1 s, after 50 warm-up renders, 2,000 renders per run, 3
runs, production server bundle. No render failed. Medians of the runs.

| Islands per page | Callers | p50 | p99 | Pages per second |
|---|---|---|---|---|
| 1 | 1 | 0.07 ms | 0.08 ms | |
| 1 | 8 | 0.05 ms | 0.2 ms | |
| 1 | 64 | 0.04 ms | 0.4 ms | |
| 20 | 1 | 0.30 ms | 2.4 ms | 2,200 to 2,700 |
| 20 | 8 | 0.6 ms | 3.9 ms | 9,100 |
| 20 | 64 | 6.1 ms | 9.5 ms | 9,900 |

With 20 islands the limit at 64 callers is the render itself: four processes at about 0.4 ms a page give 10,000
pages per second, and the rest of the latency is the queue. With one island the caller could not start renders as
fast as the pool finished them, so no throughput is given. The islands are tiny. Real components render slower,
and these numbers say what the mechanism costs, not what an application's pages will.

## Failures planted in the browser suite

Each was planted, turned the suite red in Chromium, and was removed.

| Group | Plant | What the suite showed |
|---|---|---|
| Hydration in each place | The plug leaves out the `ssr` marker | Every hydration and CSP case of `ssr-places`, `hydrate`, `ssr-choices` and the stream test of `server-rendered` failed |
| Hydration in each place | The plug leaves out the hydration script | The same, with `GZ402` in the console |
| Hydration from the dead render | The browser sets the connected `count` on a host before it hydrates | 9 failed, `Expected: "2"`, `Received: "1"`: the stale text of a silent mismatch |
| Server failures | An island that failed is filled with nothing | "a component that throws on the server" failed |
| Slots and nested islands | The plug does not fill islands in a slot | 2 failed: "islands in a slot are server-rendered" and its development case |
| Content-Security-Policy | The nonce is not given to the render | 3 failed, "Executing inline script violates ... script-src" |
| Chunks | No retry | "a chunk that fails once is loaded again" failed |

The Elixir tests of the pool also reproduced a race before its fix: a request already waiting while the only
process was being replaced was answered "no Node process is running"
(`ssr_node_test.exs`, "keeps a request that arrives while the only process is being replaced").

## Private or fragile dependencies added

| Dependency | Guard |
|---|---|
| `virtual:solid-manifest` of `@solidjs/vite-plugin`: a static manifest in a build, a resolver in development | `ssr_node_test.exs` (preload URLs), `ssr_vite_test.exs`, `ssr-choices.spec.ts` |
| The `$$moduleUrl` export that the plugin adds to each module of a server build, which is the manifest key | `ssr_node_test.exs`, "renders islands, with the script, the nonce and the chunks to preload" |
| Solid writes `<gz-slot ... data-slot="name"></gz-slot>` empty, and escapes `"` in every attribute value, so that no text of a prop can look like one | `ssr-choices.spec.ts`, `server-rendered.spec.ts` |
| Solid renders nothing outside our outer `<Errored>` for a throw, and reports the real error only to `onError` | `ssr_node_test.exs`, "names the source line of a component that throws" |
| Solid's hydration keys use only base-36 digits and capitals after the render id, so `~` ends it | `ssr-choices.spec.ts` |
| A browser that asks again for a failed module | `failed-chunk.spec.ts` |
| Node's `--enable-source-maps` gives the component's line in the stack | `ssr_node_test.exs` |
| The host element's `data-ssr="false"`, `ssr` and `data-r-*` attributes, and the template and stream container ids `gz:<id>:<name>`, which are Gizzard's own | `ssr_test.exs` |
| Vite's `ssr` environment has a module runner, and `server.middlewares` runs before the base path is stripped | `ssr_vite_test.exs` |
| Vite's preload helper reads `<meta property="csp-nonce">` | `ssr-places.spec.ts`, "islands that the browser renders work under that policy too" |
| `LazyHTML.to_tree/1` includes the content of templates | `ssr_test.exs` |

## Lint exceptions

None new. No rule was turned off or changed, and no line suppression was added. Phase 1's one line in
`assets/registry.ts` stays.

## Not covered by a test

- A release built and run, and a Dockerfile with Node. The server bundle is run from a directory with no
  `node_modules` (`ssr_node_test.exs`).
- `runtime.exs` configuration, and Gizzard's application started by a real release. `ssr_release_test.exs` starts it
  as permanent, in a VM of its own whose `PATH` holds only `node`.
- **Linux.** Everything ran on macOS only. That a closed stdin ends a Node process in a loop rests on POSIX pipes and
  Node's worker threads, and nothing in it is particular to macOS, but it was not run in a slim container.
- Data that never settles. The pool kills a process that does not answer in time, which the tests show with a loop
  and a long wait, not with a pending promise inside Solid. Gizzard's own events and pushes no longer make one.
- What a component left behind when Node reports it after the process has started another page's render of the same
  island: the log names the island, not the page.
- A component that reads `process.stdin` or writes to file descriptor 1 itself. Either breaks the channel of its
  process, which the pool then replaces.
- An Erlang crash dump of a VM with a queued render. The pool is marked as sensitive, and a test reads only what the
  logger is given.
- An adapter of the application's own that crashes or does not start. The tests do this with `Gizzard.SSR.Node`.
- That the plug's weak `etag` works with a cache or a plug that answers `If-None-Match`.
- A server-rendered island that imports CSS. Its HTML shows unstyled until its chunk loads, because the plug
  preloads only scripts.
- Sticky LiveViews and islands in a LiveComponent, on a server-rendered page. A LiveComponent's island is part of
  the first response like any other.
- Compression after the plug, HTTP/2, a CDN or a proxy that rewrites HTML, and a page with invalid UTF-8.
- A very large page: memory of the parser.
- Windows. The pool needs no `kill` any more, but was not tried there.
- Safari itself and mobile browsers. The WebKit run uses Playwright's build.

## Review fixes

An independent review of `fbac296` found 13 defects. **All 13 reproduced.** For 1 to 12 the test failed before the
fix. Number 13 changed no code, and its test pins what the README says.

| # | Defect | Fix | Test |
|---|---|---|---|
| 1 | Without a `kill` program a slow render crashed the pool, and four stopped the VM. So did a bundle that fails at boot, a pool that crashed often and, at the start, options without `bundle:` | Node ends itself when its stdin closes. `Gizzard.SSR.Keeper` starts the adapter again, outside of any restart limit | `ssr_release_test.exs`, all |
| 2 | A request that met a dead idle process crashed the pool, and the crash printed props | The request stays in the queue. The pool, its messages and its errors hold requests as functions, and it is marked as sensitive | `ssr_node_test.exs`, "keeps a request that arrives before it learns that its only process died", "prints no request when it crashes, and tells the caller" |
| 3 | Slight overload killed healthy processes and shut the pool off | The rules below | `ssr_node_test.exs`, "gives a render that started late the whole budget before it kills the process", "does not start a render whose request has waited for half the budget", "works on at its capacity when more is asked of it", "does not count a render over the budget as a process that did not start" |
| 4 | An event or a push while rendering never settled, and took the page with it | It rejects at once, with `GZ409` | `ssr_server_build_test.exs`, "an event called while the server renders"; `ssr-places.spec.ts` with `fail=event` |
| 5 | A render that Solid gave up counted as an empty success | A failed island, with the reason. Solid resolves with an empty string only then: a component that handles its own error has a script in its HTML | `ssr_server_build_test.exs`, "a render that Solid gives up"; `ssr-places.spec.ts` with `fail=data` |
| 6 | A component that throws on import held a process for 500 ms | Only the browser build tries twice | `ssr_server_build_test.exs`, "a component that throws on import is imported once" |
| 7 | An unhandled rejection ended the process, and could fail the next page | It is logged on Node's stderr as `GZ405` with the island that started it, which `AsyncLocalStorage` knows, and the process goes on. So is a throw in a timer, which had the same effect, and so does the Vite development server, which ended too | `ssr_server_build_test.exs`, "what a component leaves behind"; `ssr_vite_test.exs`, "runs on after a component left a promise that nobody catches" |
| 8 | An unquoted attribute value could start with a quote, so the script went into an attribute | It cannot, as in HTML, and such a host is left alone | `ssr_test.exs`, "for a page without an island that asks for it" |
| 9 | Error texts went to the log and to telemetry unfiltered | The rule below. A prop that is not JSON is named, and not quoted as the parser's error does | `ssr_test.exs`, "is reported in the telemetry span"; `ssr_server_build_test.exs`, "a prop that is not JSON is named, and its text is not printed" |
| 10 | A fault of the plug gave telemetry a stack trace with the page in it | It is caught inside the span, which reports `GZ609` | `ssr_test.exs`, "inside the plug is reported there too, without the page" |
| 11 | The page with and without server rendering shared a strong `etag` | It is made weak on a page that was filled. Deleting it would also lose the caching that is still right | `ssr_test.exs`, "has a weak etag, because the page without server rendering has the same one" |
| 12 | An island of a `<noscript>` in the `<head>` was filled | The parsed copy has `<noframes>` for `<noscript>`, which the parser reads as a browser with scripting reads `<noscript>`. This also mends a `<noscript>` that leaves an element open, which hid every later island | `ssr_test.exs`, "noscript in the head", "noscript that leaves an element open" |
| 13 | `createUniqueId()` gives ids with a `~`, which breaks a CSS selector | Documented in the README. A `-` or `_` in its place would be a selector, but the browser finds an island's nodes by the start of their keys, and `card-` starts those of an island `card-1` in its slot | `ssr-places.spec.ts`, "an id from createUniqueId is found by getElementById and with CSS.escape" |

The review expected number 13 also in islands that the browser renders. There Solid gives `cl-0` and so on.

**How a Node process is killed.** The pool closes the port. A thread of its own in the Node process
([assets/stdin.ts](../../assets/stdin.ts)) reads stdin, and sends the process `SIGKILL` from inside when stdin closes.
The main thread can be in a loop. No program is needed, nothing in the BEAM can fail, and the end of the VM, a crash
included, closes the pipe too. The thread starts before the bundle is loaded. It costs memory: an idle process took
57 MB in `ps` on macOS, against 41 MB for the same bundle in Node without the thread.

**How the pool is supervised.** Gizzard's supervisor has a `DynamicSupervisor` and `Gizzard.SSR.Keeper`. The adapter is
a temporary child of the first, so its end counts against nobody's limit. The keeper monitors it and starts it again
after 100 ms, doubled for each failure in a row up to 30 seconds. An adapter that does not start is logged once
(`GZ611`). It used to stop the application from starting. A pool that an application puts under a supervisor of its
own is under that supervisor's limit.

**The rules of the pool.** The budget covers what a page waits: for a process and for the render. A page waits at most
half of it for a process and is then sent as it was (`GZ603`, "every Node process was busy"). Otherwise, with more work
than the pool can do, every render would start with too little time left and be thrown away. A process is killed only
when one render has run for the whole budget. A render that started late can run on after its page was sent, and its
process is kept. The backoff counts processes in a row that ended by themselves before they had rendered anything, and
not those that ended in a render. With the review's load, 4 processes of 40 ms renders and 130 requests per second for
6 seconds, the pool served 95 to 130 pages in each second (100 is its capacity) and kept its 4 processes.

**What reaches a log.** Gizzard's own messages hold the name and the DOM id of an island, and never a prop or page
content. The error of a component is the application's own text, is printed as it is, and the line says so. Telemetry
has names, codes and counts.

## Open risks for phase 6 (forms and uploads)

- **The companion form.** Section 7.5 renders a hidden `<.form>` before the host. The plug reads only the host and
  what its `data-r-*` and `data-s-*` attributes name, so the form is ordinary page HTML. A component that reads
  `props.form` renders on the server from `data-p-*` as any prop. A `form="..."` attribute in server HTML must
  name a form that exists before the island's hydration.
- **`createForm` on the server.** It must not read `window`, and its draft store must start from the props, or the
  server and browser trees differ. The server build gives `useLive` an inert LiveView: give `createForm` and
  `createUpload` the same.
- **Upload entries.** An upload prop is read from attributes like any other. The `live_file_input` is in the
  companion form, outside the host.
- **The hydration key of an input.** Text that the user types before hydration stays in the DOM node, but the
  draft store does not know it. Phase 6 should test typing before the join on a server-rendered form.
- **Schema digest.** Forms and uploads change the digest, so a stale server bundle leaves those islands to the
  browser until it is rebuilt.
