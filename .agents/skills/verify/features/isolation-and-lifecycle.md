# An island's failure or removal does not affect the others

Each island is its own Solid root. One that throws leaves the others updating. One that the server removes is disposed at once. One whose declaration differs from the browser bundle does not start.

## Sub-features

- `isolate-render-error` keeps other islands updating when one throws while it renders.
- `isolate-effect-error` does the same when one throws in an effect.
- `lifecycle-remove` runs an island's cleanup when a server patch removes it.
- `lifecycle-add` client-renders an island that a server patch adds.
- `stale-bundle` refuses to start an island whose schema digest differs from the bundle's, with error `GZ403`.

## How to get to it (user POV)

- Open `/isolation`: `#boom-now` throws on its first render, `#boom-later` throws when `count` reaches 1, `#boom_effect` throws in an effect, and `#good` is an ordinary counter.
- Open `/toggle`: `#late` is rendered with `:if`, and the `#toggle` button removes and adds it.
- Open `/stale`: two counters. The browser test changes the first one's digest; by hand both start normally.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Isolation.** Run `node .agents/skills/verify/scripts/drive.mjs /isolation --name isolation --allow-problems --click '#inc' --expect '#good .count=1' --click '#inc' --expect '#good .count=2'`. The run passes: `#good` keeps updating. Then list the first line of each problem with `jq -r '.problems[] | split("\n")[0]' tmp/verify/<dir>/report.json`: every line is `gizzard GZ405: <boom_...> failed`. An entry that names `good`, or a `[REACTIVITY_HALTED]` message, is a failure.
- **Remove.** Run `node .agents/skills/verify/scripts/drive.mjs /toggle --name lifecycle-remove --click '#toggle' --click '#inc' --expect '#stays .count=2'`. After `click #toggle` the snapshot lists only `stays`.
- **Add.** Run `node .agents/skills/verify/scripts/drive.mjs /toggle --name lifecycle-add --click '#toggle' --click '#toggle' --expect '#late .count=1' --click '#inc' --expect '#late .count=2'`. The island that came back is ready and updates.

## Gotchas

- `/isolation` logs errors on purpose, so it needs `--allow-problems`. Without it the run fails with "console problem(s)", which is the tool working, not a bug.
- The production bundle shows a failed island as empty. A development bundle shows an error box instead; `launch.sh` builds the production bundle.
- That cleanup ran at once, and not after a delay, is not visible to `drive.mjs`. `test/browser/isolation.spec.ts` and `updates.spec.ts` check it through `window.cleanups`. Run the suite for that claim.
- `stale-bundle` cannot be reached by clicking: it needs a server and a bundle built from different declarations. `test/browser/failures.spec.ts` rewrites the digest in the response. Run the suite for it.
