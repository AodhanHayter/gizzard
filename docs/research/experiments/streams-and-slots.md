# Experiment: mirroring LiveView streams, and slots through portals

Run on 2026-12-24. This is spikes B and C of the [core design](../../design/core.md#11-delivery-plan). The lead agent reran the checks on 2026-12-24 and they agreed with the report: both scripts reproduced the same rows.

## Question

- **Spike B.** Can an island mirror a hidden `phx-update="stream"` container and always show the rows that a native stream shows, also while a form is locked?
- **Spike C.** Can a slot be a `<.portal>` into the island, so that LiveView keeps patching it and its nodes, hooks and focus survive?

## Answer

Yes to both, with corrections to the runtime.

| Part | Rule |
|---|---|
| Stream container | Read it in the hooks' callbacks, and also from a `MutationObserver` that waits while an ancestor has `data-phx-ref-lock`. |
| `sync()` | Read the attributes and the rows in one call. A prop and a stream from one render then never tear. |
| `<gz-slot>` | Leave it to Solid. Never move it. |
| LiveView's `_lv_portal_wrap_*` node | Move it into `<gz-slot>` when that element connects, and into a hidden element in the host when it disconnects. |
| Start | A client render starts in a microtask. Hydration stays synchronous. |

| Spike | Verdict |
|---|---|
| B, as first designed | Failed. The island goes stale when the container becomes empty and nothing else changes |
| B, with the lock-aware observer | Verified. Outside a lock the island equals the native stream after every step, and after an acknowledgement it equals it again. During a lock it holds its old rows |
| B, against what the server intends, under a lock | Failed, and the cause is LiveView. Its native stream is wrong after the acknowledgement in 5 of 11 lock cases. The mirror copies the same rows |
| C, slots through `<.portal>` | Verified, with the two corrections above |

## Evidence for spike B

A Playwright script drove Chromium 151 with phoenix_live_view 1.2.18 and solid-js 2.0.6. Each step compared five consumers of the same changes with a plain list that the server kept. A lock was made by typing in the surrounding `phx-change` form while the test held that event back on the wire. The planted failures went red.

| Case | Native stream | Mirror with observer | Operations in an attribute | Operations by `push_event` |
|---|---|---|---|---|
| Insert, update, delete, move, limit, `update_only`, reset | Right | Right | Right | Right |
| Rejoin, crash, live navigation | Right | Right | Right | Right |
| Reset to `[]`, or delete every row | Right | Right. Stale without the observer | Right | Right |
| Insert and delete the same row in one render | Row stays | Row stays | Row stays | Row stays |
| Lock: update twice; one delete; delete all; one reset; reset that keeps a row | Right after the acknowledgement | Right | Right | Right |
| Lock: two changes in flight | Right after the acknowledgement | Right | Row lost | Right |
| Lock: three inserts; insert then delete another row | Wrong after the acknowledgement | Same as native | Wrong | Right |
| Lock: one insert at the start; insert 4 then delete 4; insert then reset | Wrong after the acknowledgement | Same as native | Right | Right |

Operations by `push_event` arrived after the props of the same render, so a prop and its rows showed as two states.

Cost was measured with the production bundle on an Apple M4 Max: 7 page loads per case, 5 inserts at index 0 per load, cases interleaved. Times are medians with ranges.

| | 1,000 rows | 10,000 rows | Method |
|---|---|---|---|
| Page HTML, native list | 85 KiB | 850 KiB | Bytes of the HTTP response, uncompressed |
| Page HTML, mirror without server rendering | 142 KiB | 1,425 KiB | Same |
| Page HTML, mirror with server rendering | 315 KiB | 3,180 KiB | Same |
| First read of the container | 0.7 ms (0.6 to 0.8) | 6.3 ms (6.2 to 6.8) | `performance.now()` around the read |
| One insert, native | 1.6 ms (1.2 to 3.2) | 6.2 ms (4.1 to 9.8) | WebSocket `message` event to `onPatchEnd` |
| One insert, mirror with observer | 3.9 ms (3.2 to 9.3) | 19.6 ms (15.3 to 34.3) | Same |

With gzip, the 1,000-row page is 20.5 KiB for the server-rendered mirror and 7.4 KiB for the native list. The time grows with the page and not with the change, because morphdom walks every element, including those of the ignored island.

## Evidence for spike C

The same page ran once with portals and once with the fallback, slot HTML in an attribute.

| Check | Slot through `<.portal>` | Slot as HTML in an attribute |
|---|---|---|
| Slot text changes | Same nodes | Changed slot rebuilt |
| Hook in the slot | Mounted once, then updated | Mounted at the join, never updated, lost at the first change |
| Focused input while the slot changes | Text, caret and focus kept | Text and focus lost |
| LiveComponent in the slot | Works | The page fails with status 500 |
| Nested island in the slot | Local state kept, can push | Local state lost, cannot push |
| Solid `<Show>` hides and shows; server updates while hidden | Same nodes, one copy | Nodes rebuilt by an update while hidden |
| Rejoin; crash while hidden | Same nodes, one copy | Same nodes |
| Slot and prop change in a locked form | Slot changes at once, prop waits | Both wait |
| Server-rendered start | 29 of 29 server nodes kept, before and after the join | 21 of 21 kept, 3 new |

## What a real implementation must handle

- **An emptied container sends no `updated()`.** LiveView removes stream rows before it compares elements, then skips the hook when old and new are equal (`dom_patch.ts:500-512`, `view.ts:669`).
- **An observer that ignores locks is wrong.** It committed states that the server never had, and rows lost their local state.
- **LiveView's stream defect under a lock.** The unlock patch is built with an empty stream set (`view.ts:1629`), so new rows are appended whatever `at:` said. Deletes and resets act on the live document and not on the hidden clone (`dom_patch.ts:502-507`), so deleted rows can come back. One insert with `at: 0` during one keystroke misplaces a row for good. It has not been reported upstream.
- **A way around that defect.** Render the container through `<.portal>` to a target inside the LiveView but outside the form. Rows were then right in every lock and rejoin case, but they run ahead of the props while the form is locked. The target must not be `body`, where a rejoin leaves old rows behind. `[data-phx-main]` works for the main LiveView only.
- **Parking is required.** LiveView finds a teleported node with `getElementById`, which cannot see a detached node (`dom_patch.ts:904-910`). Without parking, an update to a hidden slot made a second copy.
- **Do not park `<gz-slot>` itself.** Solid builds new DOM detached, so parking the element takes it out of the tree and the slot stays missing.
- **Do not start a client render in `connectedCallback`.** If another island's effects connect the element, Solid's development build throws `PRIMITIVE_IN_EFFECT_CALLBACK` and the island stays empty. Code that the callbacks can reach must not read the Solid store either.
- **A hook in a slot that is added later** runs `mounted()` before the content reaches its final place.
- **Typed text in an unfocused slot input is cleared by the next patch or the join.** A plain LiveView input beside it lost its text too.
- **`LiveViewTest` cannot see inside a portal.** `element/2` cannot click there, and `with_target(view, "#lc")` sent the event to the parent LiveView, which crashed. A stream container moved by a portal is hidden from it too.

## The LiveView stream defect, validated
Validated on 2026-12-24 with a single-file reproduction and no Gizzard code: on LiveView 1.2.18, 1.1.36 and `main` (`535aa6e9`), an insert at the start or at an index, an insert with a limit, and an insert followed by a delete or a reset went wrong in 90 of 90 locked runs and 0 of 45 unlocked runs, in Chromium, with a busy server, the latency simulator or a slow network. Pull request [phoenix_live_view#4558](https://github.com/phoenixframework/phoenix_live_view/pull/4558) fixes it: built locally, 0 of 90 went wrong. It was open when this was written and was merged into `main` on 2026-12-24 (merge commit `8de646a2`). Its changelog entry is under v1.3, which is not released yet, so the defect stays in 1.2. Nothing was reported upstream, because it would duplicate that pull request. The reproduction is kept outside this repository at `/Users/aodhan/development/gizzard-proto/lv-stream-lock`.

## Not observed

- Firefox and Safari. A reorder kept focus because Solid uses `moveBefore`. A browser without it should lose focus, which is inferred.
- `stream_async`, a stream in a LiveComponent, nested streams, and `phx-remove` on rows.
- A nested or sticky LiveView with either mechanism.
- Two islands fed from one page's streams with different locks, and several slots on many islands.
- `phx-remove` or `JS` transitions on slot content, and a form inside a slot.
- Memory. Only HTML size and time were measured.
- Whether LiveView's `main` branch still has the stream defect.
- Rows and slots filled by the plug of the [SSR experiment](ssr-plug.md). This prototype used its own smaller plug, which found templates by text.
- Hydration with a store that is created with its props. This prototype wrote the store before `hydrate`, which the SSR experiment later found unsafe beside an island that waits for data.

## The prototype

Throwaway code, kept outside this repository at `/Users/aodhan/development/gizzard-proto/spike-dom`, commit `a725616`. Its `RESULTS.md` holds every row, and `out/` the last output of each script. Its `README.md` gives the commands to rerun the checks.
