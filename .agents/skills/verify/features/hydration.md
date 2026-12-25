# Server-rendered islands hydrate

A page that was rendered on the server shows its islands' HTML before any JavaScript runs. The client then adopts that HTML instead of rebuilding it, before the LiveView socket connects, and applies the connected render's props as an update.

## Sub-features

- `hydrate-adopt` starts each server-rendered island from the server's HTML.
- `hydrate-then-update` applies the props of the connected render after the join.
- `hydrate-async` hydrates an ordinary island that sits after one that waits for data, without duplicating its rows.

## How to get to it (user POV)

- Open `/ssr`: a `Slow` island that waits for data, then a `Rows` island and a `Counter` island. The dead render has `count` 1 and the connected render has `count` 2.
- Open `/ssr/ash`: the Ash-backed island, server-rendered.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Server HTML exists.** Run `curl -s http://127.0.0.1:4747/ssr | grep -c 'solid-island.* ssr'`. The count is 3: every host carries the `ssr` marker and has HTML inside its `data-root` child. Compare with `curl -s http://127.0.0.1:4747/toggle | grep -c ' ssr'`, which is 0.
- **Hydrate, then update.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr --name hydrate --expect '#counter .count=2' --click '#inc' --expect '#counter .count=3'`. The run passes with no console problems. `count` is 2 after the join, not the dead render's 1.
- **No duplicated rows.** In that report, the `rows` island's `text` lists `item 1`, `item 2` and `item 3` once each.
- **Other engines.** Repeat the second command with `--browser firefox` and `--browser webkit`.

## Gotchas

- `/ssr*` pages are rendered by a test-only plug, `test/support/ssr_plug.ex`. It proves the client's hydration path. It does not prove a production SSR plug, which is not built yet.
- `drive.mjs` cannot show that the server's DOM nodes were kept: a rebuilt island looks the same in a screenshot. `test/browser/hydrate.spec.ts` tags the server's nodes before the bundle runs and checks them afterwards. Run the suite for that claim.
- A late `hydrate()` in Solid silently becomes a client render, with a clean console. A clean run is therefore not proof of hydration on its own.
- After live navigation there is no dead render, so islands are client-rendered. No page in the test application navigates yet.
