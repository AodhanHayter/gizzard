# Props reach an island and update it

A LiveView passes assigns to an island as props. When an assign changes, the island shows the new value, only the changed prop is sent, and Solid updates only the DOM that depends on it.

## Sub-features

- `props-initial` renders an island with the props of the first render.
- `props-update` applies a changed prop after a server event.
- `props-list` updates one row of a keyed list, and reorders rows, without rebuilding the others.
- `props-one-attribute` sends only the prop that changed.
- `props-rejoin` shows the server's values again after a disconnect and reconnect, and keeps client-only state.

## How to get to it (user POV)

- Open `/toggle`: two `Counter` islands, `#stays` and `#late`, fed from one `count` assign.
- Open `/rows`: a `Rows` island keyed by `id` and a second one, `#coded_rows`, keyed by `code`.
- Open `/probe`: one `Probe` island with every kind of prop, used by the property test in `test/browser/probe.spec.ts`.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Initial and update.** Run `node .agents/skills/verify/scripts/drive.mjs /toggle --name props-update --expect '#stays .count=1' --click '#inc' --expect '#stays .count=2' --expect '#late .count=2'`. The run passes, and the snapshot after the click shows `"count":2` in the props of both islands.
- **One attribute.** In the same report, subtract `bytesReceived` of the snapshot before `click #inc` from the one after it. The click's frame is under 200 bytes, against about 750 for the join, because it carries `count` for two islands and not their `label` props.
- **List row.** Run `node .agents/skills/verify/scripts/drive.mjs /rows --name props-list --click '#rename' --click '#reverse'`. After `rename` the second row's `name` is `renamed` in both islands. After `reverse` the order is `r3, r2, r1` and the middle row is still `renamed`.
- **Rejoin.** Run `node .agents/skills/verify/scripts/drive.mjs /toggle --name props-rejoin --click '#inc' --click '#stays button' --expect '#stays button=clicked 1' --disconnect --connect --expect '#stays button=clicked 1' --expect '#stays .count=1'`. The local click count survives the rejoin. The server count is back to `1`, because the LiveView mounted again.

## Gotchas

- `--absent` looks at all frames since the page loaded. It cannot prove that one later frame lacks a value. Use the byte counts, or a test in `test/browser/` that records frames per step, as `test/browser/updates.spec.ts` does.
- DOM node identity (that a row's element was kept, not rebuilt) is not visible to `drive.mjs`. `test/browser/updates.spec.ts` proves it with a `MutationObserver`. Run the suite for that claim.
- After a rejoin the server state restarts and local Solid state does not. This is the designed behaviour, not a bug.
- A spread (`{@props}`) or a computed prop is resent even when its value did not change. Only plain `@assign` props are sent alone.
