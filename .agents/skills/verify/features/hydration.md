# Server-rendered islands hydrate

A page that was rendered on the server shows its islands' HTML before any JavaScript runs. The client then adopts that HTML instead of rebuilding it, before the LiveView socket connects, and applies the connected render's props as an update.

## Sub-features

- `hydrate-adopt` starts each server-rendered island from the server's HTML.
- `hydrate-then-update` applies the props of the connected render after the join.
- `hydrate-async` hydrates an ordinary island that sits after one that waits for data, without duplicating its rows.
- `hydrate-places` hydrates islands in the root and app layouts, a LiveView, a nested LiveView and slots.

## How to get to it (user POV)

- Open `/ssr`: a `Slow` island that waits for data, then a `Rows` island and a `Counter` island. The dead render has `count` 1 and the connected render has `count` 2.
- Open `/ssr/layouts` (layouts and a nested LiveView), `/ssr/nested` (islands in a slot, one fed by a stream) or `/ssr/deferred` (async data and a `lazy` part).
- Open `/ssr/ash`: the Ash-backed island, server-rendered.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Server HTML exists.** Run `curl -s http://127.0.0.1:4747/ssr | grep -o '<solid-island ssr' | wc -l`. The count is 3: every host carries the `ssr` marker and has HTML inside its `data-root` child. Compare with `curl -s http://127.0.0.1:4747/toggle | grep -c 'solid-island ssr'`, which is 0.
- **Hydrate, then update.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr --name hydrate --expect '#counter .count=2' --click '#inc' --expect '#counter .count=3'`. The run passes with no console problems. `count` is 2 after the join, not the dead render's 1.
- **No duplicated rows.** In that report, the `rows` island's `text` lists `item 1`, `item 2` and `item 3` once each.
- **Layouts and nesting.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/layouts --name places --expect '#in-view .count=2' --expect '#in-child .count=2' --expect '#in-app-layout .count=1' --expect '#in-root-layout .count=1'`.
- **Slots.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/nested --name nested --expect '#outer-counter .count=2' --click '#inc' --expect '#outer-counter .count=3'`.
- **Other engines.** Repeat the `/ssr` command with `--browser firefox` and `--browser webkit`.

## Gotchas

- `drive.mjs` cannot show that the server's DOM nodes were kept: a rebuilt island looks the same in a screenshot. `test/browser/ssr-places.spec.ts`, `hydrate.spec.ts` and `ssr-choices.spec.ts` check them. Run the suite for that claim.
- A late `hydrate()` in Solid silently becomes a client render, with a clean console. A clean run is therefore not proof of hydration on its own.
- After live navigation there is no dead render, so islands are client-rendered.
- `/ssr/dead` is a controller's page with no LiveView, so `drive.mjs`, which waits for a join, cannot drive it. Use `curl`.
- The `?dev=vite` pages need the Vite development server on port 4748, which only the browser suite starts.
