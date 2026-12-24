# Gizzard prior-art research

Research done on 2026-12-23, before any design work. Gizzard embeds SolidJS components in Phoenix LiveView. It must match the functionality of [live_solidjs](https://github.com/youfun/live_solidjs) with a better implementation and a much better developer and agent experience.

This page is the synthesis. The six reports under [`prior-art/`](prior-art/) hold the evidence, with each claim cited to a file and line at a pinned commit, or to a URL.

## Reports

| Report | Subject | Pinned | Lines | Evidence |
|---|---|---|---|---|
| [live_solidjs](prior-art/live_solidjs.md) | The baseline: 150-item parity checklist, lineage, Solid correctness review | `28643db6` (0.0.1), branch 0.0.2 `35756379` | 920 | Examples app run in headless Chromium; test suites run |
| [live_vue](prior-art/live_vue.md) | The most developed library of the family | `b3799358` (1.2.3) | 665 | Source reading; Elixir findings marked DERIVED were not run |
| [live_react](prior-art/live_react.md) | The leanest library; the minimal core | `32b2bf3b` (2.0.0) | 727 | Pinned source run in memory; no browser |
| [live_svelte](prior-art/live_svelte.md) | The oldest and most used; 125 issues sorted by theme | `767b2d7c` (0.18.0) | 821 | Library code run in a scratch copy with jsdom |
| [client-landscape](prior-art/client-landscape.md) | Solid 2, the LiveView JS client, build tools, SSR runtimes, other bridges | solid `f61fcd27`, phoenix_live_view `27cc8be1` | 700 | Store, error and optimistic-update claims run against npm packages |
| [elixir-landscape](prior-art/elixir-landscape.md) | Elixir 1.20, LiveView extension points, Ash, TypeScript generation, agent tooling | elixir `4a286926`, ash `008c6b54` | 601 | Seven experiments run, on slightly older local builds |

Citation spot check: every sampled `file:line` in live_svelte (20 of 20) resolved in the clone. In live_solidjs 69 of 82 resolved; the other 13 are paths inside `live_solidjs_examples/` written without that prefix. In live_react 25 of 27 and in live_vue 10 of 12 resolved; the rest point into dependencies, and the reports label them so.

## What the four libraries are

| | live_solidjs | live_vue | live_react | live_svelte |
|---|---|---|---|---|
| Version | 0.0.1 | 1.2.3 | 2.0.0 | 0.18.0 |
| GitHub stars | 4 | 590 | 270 | 1,660 |
| Last push | 2026-02 | 2026-09 | 2026-09 | 2026-10 |
| Props transport | Whole props, merged on the client | JSON Patch | JSON Patch (ported from live_vue) | Patch plus the full value |
| Hydrates server HTML inside a LiveView | No (ran) | Probably not (source) | No (source, server half ran) | No (ran) |
| Per-component prop declarations | No (unconnected pieces in 0.0.2) | No | No | No |
| TypeScript generated from Elixir | No | No | No | No |
| Ash forms as props | Not tested | Encoder raises | Encoder raises (ran) | Not tested |

live_solidjs is mostly a graft. Its Elixir side is copied from live_react 1.1.0, with streams, the encoder and forms copied from live_vue. The original Solid work is mainly its store-based hook ([lineage analysis](prior-art/live_solidjs.md#11-lineage-analysis)). So the family shares one design, and its faults.

## Findings that more than one report reached

1. **Server-rendered HTML is not hydrated inside a LiveView, in any of the four.** LiveView's join patch changes or removes the marker that says "this came from the server", so the client renders again from scratch, or in live_solidjs appends a second copy. Solid also does not support late hydration, and LiveView hooks mount late ([solid#3845](https://github.com/solidjs/solid/issues/3845)). The proposed answer is to hydrate every island before `liveSocket.connect()`. Nobody has proved that in a browser.
2. **LiveView's `__changed__` is not the old prop value.** For a computed prop such as `Enum.filter(@items, ...)` it holds the old source assign. live_vue (open issue #160) and live_react 2.0 both build wrong patches from it. Gizzard should diff only against props it sent itself, or send whole changed props.
3. **Payloads must describe themselves.** The libraries use a separate flag to say whether a payload is full or a diff, and that flag goes stale. Diffs carried in DOM attributes can also be merged away while a parent form is locked: live_svelte's client showed `a b c e` when the server had `a b c d e`, with no error. Each payload needs a version and its base version, and the client needs a way to ask for a snapshot.
4. **Whole changed props plus Solid's keyed `reconcile` is enough to start.** In test runs it did the same DOM work as JSON Patch. Patches save only bandwidth, and live_react's patch code (over 600 lines) holds its worst bugs. live_svelte's diff saves nothing on lists, because it sends the patch and the full value: 22,405 bytes where the patch alone was 55.
5. **Encoding must be an allow-list on every path to the browser.** live_svelte sends every field of a struct without `@derive`, including `password_hash`. Ash records carry private attributes, and a page's `rerun` field held the actor with its token. `push_event` payloads skip custom encoders entirely.
6. **Users struggle with tooling, not components.** Of live_svelte's 125 issues, 31% are dev setup and 18% are SSR; with deployment and version support that is 54%. The installer, the build and a `doctor` task matter more than extra features.
7. **Unchecked agent docs go wrong.** live_vue's agent-facing files contain eight errors. Every documented snippet should compile in CI.
8. **Unmounting is late.** The libraries wait for a navigation event before disposing, so a component removed with `:if` keeps its timers. Dispose at once, and delay only during navigation.

## What has changed since live_solidjs was written

- **Solid 2.0 is stable.** `solid-js` is at 2.0.6; 2.0.0 was published on 2026-11-17 (checked on the npm registry). live_solidjs targets 1.9. Stores, effects, async and package names changed, and the Vite plugin is now `@solidjs/vite-plugin`.
- **LiveView 1.2** adds `beforeUpdate(toEl)`, JSON encoding of `%JS{}` commands, shipped TypeScript types, colocated JS with `extension` and `manifest` options, and `phx:before-navigate`.
- **Stock `mix phx.new` cannot compile Solid JSX.** It uses the esbuild command line, which has no plugins. `phoenix_vite` 0.6.1 is the practical route today. Volt supports only Solid 1.x.
- **`nodejs` before 3.1.4 can return one request's response to another** (CVE-2026-33872, checked in the GitHub advisory database).

## Positions the evidence supports

These are starting positions for design, not decisions.

| Topic | Position | Main evidence |
|---|---|---|
| Solid version | 2.x only | [client-landscape §1](prior-art/client-landscape.md#1-solidjs-today) |
| Minimum LiveView | 1.2 | [client-landscape §4](prior-art/client-landscape.md#4-the-liveview-javascript-client-today) |
| Component declaration | One Elixir declaration per Solid component that emits real `attr` and `slot`, so HEEx checks call sites | [elixir-landscape §8](prior-art/elixir-landscape.md#8-opportunities-ranked), experiment E1 |
| Events | Generated functions that the Elixir 1.20 type checker verifies | elixir-landscape experiment E2 |
| TypeScript | Generated from the same declaration on compile, with a `--check` mode | [elixir-landscape §4](prior-art/elixir-landscape.md#4-typescript-generation-from-elixir) |
| Props transport | Versioned snapshots of changed top-level props, applied with keyed `reconcile`; patches later, after measuring | Finding 3 and 4 above |
| Encoder | One allow-list encoder, Ash-aware, used for props, events and SSR; unknown structs raise with the fix in the message | Finding 5 above |
| Isolation | An error boundary and loading boundary per island, and `flush()` after each update | [client-landscape §2](prior-art/client-landscape.md#2-solid-primitives-an-integration-should-build-on) |
| `socket` prop | Never required | live_solidjs and live_react both break silently without it |
| Build | Vite through `phoenix_vite`; Vite owns file hashing | live_react loads its app twice in production |
| SSR | Optional adapter; failure falls back to client rendering in dev and production | [live_svelte §9](prior-art/live_svelte.md#9-ideas-for-gizzard-ranked) |
| Agent experience | Igniter installer, `usage-rules.md`, `mix gizzard.doctor`, snippets compiled in CI | [elixir-landscape §6](prior-art/elixir-landscape.md#6-installers-and-agent-friendliness) |

Things no library in the family does, and that look feasible: optimistic updates that roll back, shared context across islands, slots that remain LiveView-owned DOM, deferred props driven by `assign_async`, and Ash forms as a first-class prop.

## Experiments to run before design is fixed

Ordered by how much each could change the design.

1. **Hydration before the socket connects.** Done: see [experiments/hydration.md](experiments/hydration.md). Original question: in a real browser, with LiveView 1.2 and Solid 2, check that the server's DOM node is the same node after hydration and after the join. Cover nested LiveViews, `live_session` navigation and sticky views.
2. **Lost updates under a locked form.** Done: see [experiments/wire-and-macros.md](experiments/wire-and-macros.md). A full value in an attribute loses nothing under a lock, and a version number changed no outcome, so this replaces the "versioned snapshots" position above. [experiments/streams-and-slots.md](experiments/streams-and-slots.md) covers streams under a lock. Original question: repeat live_svelte's test ([Appendix A](prior-art/live_svelte.md#appendix-a-how-the-run-results-were-produced)) against a versioned payload, in a browser.
3. **Change tracking for computed props.** Done: see [experiments/wire-and-macros.md](experiments/wire-and-macros.md). A computed prop is always correct when it is sent whole, and it is resent when its source changes, even if its result is the same. The script in live_vue#160 itself was not run. Original question: run the script in live_vue#160. Two researchers were stopped by this machine's command guard, so the finding rests on source and the open issue.
4. **Inline Solid through `ColocatedJS`.** Check that the Solid Vite plugin compiles a `.tsx` file under `_build/phoenix-colocated`. All of this remains. The design defers it to phase 8.
5. **Memory cost of keeping encoded props per island.** Done: see [experiments/wire-and-macros.md](experiments/wire-and-macros.md). Kept props cost 73,421 bytes of off-heap binary per LiveView with 1,000 rows, against 7 bytes for whole-prop sends, so Gizzard keeps none. Original question: measure with 1,000 rows and 100 sessions, to decide between diffing and whole-prop sends.
6. **SSR runtime.** Check whether Solid 2's server build runs in QuickBEAM, and benchmark it against a Node pool. Both remain. [experiments/ssr-plug.md](experiments/ssr-plug.md) ran the server build in one long-running Node process, without a pool.
7. **Ash experiments on current versions.** They ran on Ash 3.33.3 and ash_phoenix 2.3.25; the pins are 3.42.1 and 2.3.27. The Ash part remains. The macro and type-checker part was repeated on Elixir 1.20.5 and LiveView 1.2.18 in [experiments/wire-and-macros.md](experiments/wire-and-macros.md).

## Decisions

Made by the owner on 2026-12-23.

1. **Target: the combined feature set.** live_solidjs 0.0.1 plus its unmerged 0.0.2 branch, which adds props diffing, `s-on:` handlers, named slots, a sigil, a prop schema and five more hooks. The [parity checklist](prior-art/live_solidjs.md#10-feature-parity-checklist) has 150 items, 17 of them from 0.0.2; 15 are marked as bugs in the original and 3 as documented but missing. Gizzard meets the intended behaviour where the original is broken.
2. **Solid 2 only.** Supporting 1.9 would double the store, effect and compiler code.
3. **Vite is required.** Stock `mix phx.new` cannot compile Solid JSX.

## Not verified

- Hydration, lazy loading and slot behaviour in a real browser for live_vue and live_react. Only live_solidjs was run in Chromium.
- Performance and memory figures quoted from issue reporters.
- live_vue's Elixir-side findings marked DERIVED: spread props freezing on LiveView 1.2, and nested structs bypassing the encoder.
- Claims of the form "none of the four libraries does this" rest on reading their hooks and searching their source. A feature under an unusual name could have been missed.
