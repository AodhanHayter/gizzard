# A LiveView stream is a list prop

An island's `{:stream, t}` prop holds the rows of a LiveView stream. Every `stream/4` operation changes the island's list as it changes a native stream.

## Sub-features

- `stream-ops` mirrors inserts, updates, deletes, limits and resets.
- `stream-empty` empties the island when the stream is emptied and nothing else changes.
- `stream-state` keeps a row's local state while other rows change and across a rejoin.
- `stream-locked` holds the rows while a form around the stream is locked, and matches the native stream after.
- `stream-outside` renders the island through `<.portal>` to a target outside the form, where no lock reaches it.
- `stream-ssr` hydrates server-rendered rows and keeps their nodes.

## How to get to it (user POV)

- Open `/streams`: a native stream `#native` beside the `Feed` island `#feed`, fed by the same operations. The buttons `#insert-end`, `#insert-top`, `#update-first`, `#delete-first`, `#reset`, `#empty` and `#bump` apply them. Each row of the island has a button that counts local clicks.
- `?form=1` puts both inside a `phx-change` form, and `?out=1` renders the island through a portal to `#outside`.
- Open `/ssr/streams` for the server-rendered page.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Operations.** Run `node .agents/skills/verify/scripts/drive.mjs /streams --name stream-ops --click '#insert-top' --expect '#feed li:nth-child(1) span=Line 8' --expect '#native li:nth-child(1)=Line 8' --click '#update-first' --expect '#feed li:nth-child(2) span=changed' --expect '#native li:nth-child(2)=changed' --click '#delete-first' --expect '#feed li:nth-child(2) span=Line 2' --click '#reset' --expect '#feed li:nth-child(1) span=Line 9' --expect '#feed li:nth-child(2) span=Line 2'`. Each `#feed` value equals the `#native` one.
- **Emptied.** Run `node .agents/skills/verify/scripts/drive.mjs /streams --name stream-empty --click '#empty' --expect '#feed ul=' --expect '#native=' --click '#insert-end' --expect '#feed ul li span=Line 7'`.
- **Row state.** Run `node .agents/skills/verify/scripts/drive.mjs /streams --name stream-state --click '#feed li:nth-child(2) button' --expect '#feed li:nth-child(2) button=1' --click '#insert-top' --expect '#feed li:nth-child(3) button=1' --disconnect --connect --expect '#feed li:nth-child(2) button=1' --expect '#feed li:nth-child(1) span=Line 1'`. After the rejoin the mount has its three rows again, and the second kept its count.
- **Server-rendered.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/streams --name stream-ssr --click '#feed li:nth-child(2) button' --expect '#feed li:nth-child(2) button=1' --click '#insert-top' --expect '#feed li:nth-child(1) span=Line 8' --expect '#feed li:nth-child(3) button=1'`.
- **Under a lock.** After `stop.sh`, run `devenv shell -- bash -c 'npm run build && npm run build:test-app && npx playwright test stream-locks --project chromium'`. Every test passes, among them the cases that assert that LiveView 1.2's native stream is wrong.

## Gotchas

- `drive.mjs` cannot keep a form locked, so `stream-locked` and `stream-outside` are proven by `test/browser/stream-locks.spec.ts`.
- A case there that fails with "LiveView 1.2 fixed the locked-stream defect" means that a release of 1.2 has phoenix_live_view#4558. Delete that case's `defect` mark. LiveView 1.3 has the fix, and there the same cases expect the right rows.
- Never push an event from the page while a test holds a form locked: LiveView takes its reply as the form's acknowledgement. The tests send ops with `POST /ops/<topic>`.
- An insert and a delete of one new row in one render leave the row, in a native stream too.
