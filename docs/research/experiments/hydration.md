# Experiment: hydrating Solid islands inside LiveView

Run on 2026-12-24. This answers experiment 1 in the [research synthesis](../README.md#experiments-to-run-before-design-is-fixed).

## Question

How must Gizzard mark and hydrate server-rendered Solid islands so that the server's DOM nodes survive hydration and LiveView's join, wherever an island appears?

## Answer

Hydrate before `liveSocket.connect()`, from the props the dead render used. Use a custom element that starts itself.

```heex
<solid-island id={@id} phx-hook="Bridge" phx-update="ignore" data-name="Counter" data-props={json} ssr>
  …output of renderToString(…, { renderId: @id })…
</solid-island>
```

| Part | Rule |
|---|---|
| Host element | One custom element carries `phx-hook` and `phx-update="ignore"`. The join and later patches never touch its children. |
| SSR marker | A plain attribute, `ssr`. LiveView strips `data-*` attributes from ignored elements, so `data-ssr` is removed by the join. |
| Props | `data-props` holds the dead-render props until the join, then every update. `attributeChangedCallback` reconciles them into the island's store. |
| Render id | The host's DOM id, on the server and the client. The caller supplies a stable id. |
| Hydration script | `generateHydrationScript()` once in the root layout `<head>`, before the bundle. |
| Start | `hydrate` if `ssr` is present, otherwise `render`. After live navigation there is no dead render, so islands are client-rendered. |
| Stop | `disconnectedCallback` disposes, after a microtask and an `isConnected` check, because a move also fires it. |
| Hook | Only lends the island `pushEvent` and the other LiveView calls. |

## Evidence

A Playwright script drove Chromium 151 through 13 scenarios in 5 modes, 99 table rows in all. Before any bundle ran, an inline script tagged each server-rendered node with a JS property. The check then counted the tagged nodes that were still connected after hydration and after the join. Two runs by the prototype's author and one independent rerun gave identical tables.

Versions: phoenix 1.8.19, phoenix_live_view 1.2.18, solid-js 2.0.6, `@solidjs/vite-plugin` 3.0.1, vite 8.4.6.

| Scenario | Hydrate in `mounted()` | Hydrate before connect (scan) | Custom element |
|---|---|---|---|
| One island; three islands; nested LiveView; dead view | Nodes kept | Nodes kept | Nodes kept |
| Second root LiveView on the page | 9 of 18 nodes rebuilt; typed text and focus lost | Nodes kept | Nodes kept |
| Islands in the root and app layouts | 18 of 27 nodes rebuilt | Nodes kept | Nodes kept |
| Socket 2 s late: interactive before the join | No | Yes | Yes |
| Server prop update | 1 text node changed | 1 text node changed | 1 text node changed |
| Island added then removed by a patch | Disposed | Disposed | Disposed |
| Island that the join removes | Never started | Leaked | Disposed |
| Reconnect; LiveView crash | Nodes and local state kept | Kept | Kept |
| Typing in a surrounding `phx-change` form | Kept | Kept | Kept |
| Two islands swapped by the server | Nodes and local state kept | Kept | Kept |

## What a real implementation must handle

- **Late hydration is silent.** After a hydration pass ends, Solid sets `_$HY.done`, and a later `hydrate()` becomes a client render with a clean console, in development too.
- **Wrong props hydrate silently.** Hydrating from the connected props left stale text on screen with no warning. Always hydrate from the dead-render props, then apply the connected props as an update.
- **A missing hydration script kills the bundle** before LiveView connects. Fail with a message that names the fix, and never let one island's error stop `connect()`.
- **A mismatched render id leaves inert HTML.** Development warns; the production bundle says nothing.
- **An island in the root layout cannot push events.** Its hook belongs to LiveView's "dead view", so `pushEvent` rejects even while the page's LiveView is connected.
- **After a crash, local state and server state disagree.** The island kept its local count while the server count restarted. Decide whether islands are told.
- **Detecting the connected render without a `socket` prop** used `Process.get(:"$phx_transport_pid")`, a private key. Find a public signal or guard this with a test.
- **Nested LiveViews did not miss the hydration window**, contrary to the research. LiveView applies all join patches in one synchronous loop.

## Not observed

- `lazy` components and async data, sticky LiveViews, `<.portal>`, and islands inside streams.
- A root-layout island across live navigation.
- `pushEvent` from an island while a form is locked.
- Firefox and Safari.
- The production bundle for every row. The rows that used it matched the development bundle.

## The prototype

Throwaway code, kept outside this repository at `/Users/aodhan/development/gizzard-proto/hydration`, commit `f192cf5`. Its `RESULTS.md` holds the full table, and the Solid and LiveView source lines behind each surprise. Its `README.md` gives the commands to rerun the check.
