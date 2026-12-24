# Experiment: server rendering in a plug

Run on 2026-12-24. This is spike D of the [core design](../../design/core.md#11-delivery-plan). It repeats the scenarios of the [hydration experiment](hydration.md) with a different server side. The lead agent reran the check on 2026-12-24 and it agreed with the report: 30 of 30 rows identical.

## Question

Can the component emit an empty host, and a plug fill every island in the finished HTML, with the same hydration result as HTML rendered inside HEEx? The spike also adds the inner `data-root` element, one dynamically imported chunk per island, and an awaited `ready`.

## Answer

Yes. All 13 scenarios (15 rows) ran in the development and the production bundle, and all 30 rows equal the original "Custom element" rows in every cell. The original has no production row for 8 of the 15, so those were compared with its development row.

| Part | Verdict |
|---|---|
| Plug, batch render, inner `data-root`, dynamic chunks, awaited `ready` | Verified |
| Finding islands with a structural parse | Verified, but LazyHTML alone cannot say where to splice |
| Awaiting chunks before `connect()` | Verified. It costs one round trip without preload links, and about nothing with them |
| A late chunk is cleared and client-rendered | Verified |
| A failed chunk is client-rendered | Failed. Chromium never requests it again, so the island stays inert |
| Server failure policy | Verified after a change: the outer `<Errored>` hides a server throw |
| Async data under `<Loading>` | Verified after a change: the store must be created with its props |
| CSP with a nonce; layouts, nesting, controller page, live navigation | Verified |

## Evidence

Playwright scripts drove Chromium 151. Versions: phoenix 1.8.19, phoenix_live_view 1.2.18, solid-js 2.0.6, lazy_html 0.1.17, vite 8.4.6. Two planted failures, the plug switched off and every island missing the pass, turned the comparison red. A second run gave an identical table.

| Check | Result |
|---|---|
| 13 text positions that look like an island (comment, script, template, attribute and others) | The parse filled only real elements. The text scan filled 8 that the parse left alone, and every island on that page lost its server HTML |
| Store created with its props, 52 combinations of islands, render call and bundle | All clean |
| Store created empty and written before `hydrate`, same 52 | 12 damaged, with duplicated rows. The production bundle prints nothing |
| One component throws on the server | The other islands hydrate, and the thrower is client-rendered |
| Render needs 3 s, budget 1 s | Page sent after 1,011 ms without island HTML. The Node process was killed and restarted |
| Normal page requested 200 ms behind a slow one, one Node process | Took 874 ms, sent without island HTML |
| Node dead | Page sent as it was, islands client-rendered |
| One chunk hangs, 5 s limit | `connect()` called at 5,037 ms |

Time from navigation start to `connect()`, in ms. Production bundle, gzipped, cold cache, Chrome's throttling presets, medians of 5:

| Network | No SSR, no wait | SSR, no preload links | SSR with `modulepreload` |
|---|---|---|---|
| Loopback | 30 | 40 | 38 |
| Fast 4G | 595 | 776 | 610 |
| Slow 4G | 2162 | 2756 | 2197 |

Cost of finding islands and of the whole request, with 20 small islands. Parser times are medians of 7 rounds. Request times are the difference of medians of 100 sequential loopback requests, plug on against plug off:

| Page | Find islands | Whole request, added | Of which rendering in Node |
|---|---|---|---|
| 10 KB | 0.162 ms | 0.84 ms | 0.31 ms |
| 100 KB | 0.635 ms | 1.31 ms | 0.35 ms |
| 1 MB | 5.097 ms | 5.21 ms | 0.37 ms |

A page with no island never reaches the parser: 0.012, 0.122 and 1.185 ms. The islands are tiny, so these are costs of the mechanism and not of rendering real components.

## What a real implementation must handle

- **Create the store with its props.** While any earlier island waits for async data or `lazy`, Solid holds store writes, so an island whose store is written before `hydrate` hydrates from an empty store.
- **Number, parse, splice.** Put a number on every textual candidate in a copy of the page, parse the copy, and use the numbers found on real elements as offsets into the original bytes. `LazyHTML.to_html` dropped the doctype, decoded entities and rewrote quotes. The number must be unquoted (reasoned, not run), and the next character must be checked, or `<solid-islands>` matches.
- **Depend on `lazy_html`.** LiveView lists it as optional (`mix.exs:57`).
- **Skip hosts in `<noscript>`.** A host inside a `<template>`, which includes every island in a `<.portal>` slot, is not filled either. It is client-rendered.
- **Put the script inside the first filled host,** before `data-root`. No `<head>` has to be found, and the join never removes it.
- **Headers.** Delete an earlier `content-length`, and skip a response that has `content-encoding`. Chunked responses and `send_file` give the callback no body.
- **Treat a rendered outer fallback as a failure.** The `<Errored>` boundary makes `renderToString` succeed with the error box. Only the `onError` option gets the real error (`solid-js/dist/server.js:1970`).
- **Kill a render that is over budget,** because a synchronous render cannot be interrupted. Use a pool, and a restart backoff. The spike had neither.
- **Send `console.log` to stderr** when stdout carries the protocol.
- **Pass Vite's client manifest.** `lazy` throws without it (`solid-js/dist/server.js:2468`). With `renderToString`, lazy content is missing from the first render after a boot.
- **Keep the server HTML when a chunk fails or is late.** Clear it in the same task as `render`.
- **A failed `import()` is final for that URL.** A second call failed at once with no request, after an aborted request and after a 503. A changed URL (`?retry=1`) loaded.
- **`await renderToStream` keeps every node** and does not fetch the data again. The time budget then also covers the wait.
- **A component's own `<Errored>` that catches a server-only throw keeps its fallback in the browser.** Do not read `window` while rendering.
- **Untrusted raw HTML** that holds a real `<solid-island>` element is rendered by the plug.

## Not observed

- Firefox and Safari, in particular whether they retry a failed `import()`.
- Stream holders and slot content as render input. Hosts here had `data-p-*` props only.
- The Vite development adapter, a Node pool, telemetry, log rate limiting and the `data-schema` digest.
- A Node bundle that fails at boot, and async data that never settles.
- `await renderToStream` under concurrent load, or with a slow source.
- Retrying a failed chunk with a changed URL inside the runtime. Only the `import()` itself was tested.
- Memory used by the parser.
- Sticky LiveViews, HTTP/2, and a CDN or proxy that rewrites HTML.

## The prototype

Throwaway code, kept outside this repository at `/Users/aodhan/development/gizzard-proto/spike-ssr`, commit `3da2c44`. Its `RESULTS.md` holds the full tables and the source lines behind each surprise. Its `README.md` gives the commands to rerun the checks.
