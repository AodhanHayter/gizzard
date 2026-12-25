# Phase 4 notes

Phase 4 gave an island the two kinds of content that LiveView keeps owning: a LiveView stream as a list prop,
mirrored from a real stream container, and HEEx slots rendered inside the island through `<.portal>`. This file
records where the code differs from [core.md](core.md), what the design left open, what a stream costs, what no
test covers and what phase 5 should watch.

## The locked-stream defect of LiveView 1.2

`test/browser/stream-locks.spec.ts` runs eleven cases inside a `phx-change` form whose change is held back, in
the three engines, on LiveView 1.2.18. After the acknowledgement the island equals the native stream in all of
them. In five of them the native stream is wrong: an insert at the start, an insert at an index, an insert with
a limit, an insert followed by a delete, and an insert followed by a reset. Those cases assert that the native
stream differs from what the server intends, with the message `LiveView fixed the locked-stream defect
(phoenix_live_view#4558): delete this exception`. With the island rendered through `<.portal>` to a target
outside the form, all eleven are right.

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 3.1 | A slot that declares attributes is a compile error (`GZ106`). A `:let` at a call site is not: a bare variable gets `nil`, and a pattern raises LiveView's own `:let` error when the page renders | A `:let` is part of the call, which the declaration cannot see. LiveView records no `:let` in what a component can inspect |
| 3.2 | A stream is never `null`: left out, `nil` and `[]` are an empty list. A stream inside another type, a nullable one included, is `GZ102` | The container is always there to mirror, and a rejoin cannot change what an empty stream means |
| 3.2 | The rows of a `{:stream, t}` are objects: a shape, `{Module, fields}`, an Ash resource or `:map`. A scalar, a list or a custom type is `GZ102` | The component identifies a row by the `__dom_id` that the runtime adds to it |
| 5.1 | The host carries `data-r-<prop>`, the id of the stream's container, and `data-s-<slot>` | The runtime learns which props are streams from the page, as it does the other props |
| 5.1 | The default slot's portal is `<id>-inner_block` and its mark `data-s-inner_block`. A prop or slot named `children` beside it is `GZ105` | It keeps one rule for the names of slots |
| 5.5, 6 | A stream row is as strict as a push payload: a key that its shape does not name, or a struct where a shape is declared, raises | The brief asks for it. A prop still sends the declared fields only |
| 6 | A value other than a stream, `nil` or `[]` for a stream prop raises `GZ301` | The `:for` over a plain list of maps would match nothing and show no rows |
| 5.7 | `GZ416` counts the places where Solid inserts the slot's element, one microtask after | A DOM node in the second place has already left the first, so the DOM cannot tell |
| 5.7 | The runtime copies the template's node whenever LiveView's is not there, not only before the join | After a patch LiveView's node is there, so the case is the dead render's |
| 7.2 | A slot prop is in the store as a function that returns the one element | The element is made where it is first placed, so that its hydration key matches the server's |
| 9.6 | `slot_html/2` returns the HTML of the slot without LiveView's wrapper. `island/2` does not find an island inside a slot | LazyHTML does not search a template |

## Where the design was wrong or underspecified

- **The workaround for a locked form (5.5).** The design moves the stream's container out of the form. A user
  cannot move the container alone, because the generated component renders it beside the host. Rendering the
  whole call through `<.portal>` works, and then neither the rows nor the props wait, so the caveat that rows
  run ahead of props does not arise.
- **A lock is released by a later reply (5.6).** LiveView takes the reply to a later event of the same view as
  the acknowledgement of an earlier one. An event sent while a form waits therefore unlocks the form early. This
  happened with an event that the page pushed. That an island's event does the same follows from `element_ref.ts`
  and was not run. The lock tests send their operations from outside the page for this reason.
- **One render, one row (5.5).** LiveView applies the deletes of a render before its inserts, so an insert and a
  delete of one new row in one render leave the row. The island does what the native stream does.
- **The default slot (2.2).** LiveView gives a component its `inner_block` whenever the call has a body, also one
  that holds only named slots. `props.children` is then an element with nothing to see in it.

## Lint exceptions

None new. Phase 1's one line in `assets/registry.ts` stays, and no rule changed.

## Private or fragile dependencies added

| Dependency | Guard |
|---|---|
| `data-phx-ref-lock`, which the stream mirror waits for | `stream-locks.spec.ts` |
| The `_lv_portal_wrap_` prefix of a teleported node, and that LiveView adopts a node with that id | `slots.spec.ts`, `server-rendered.spec.ts` |
| LiveView leaves a teleported node where it is while the target contains it | `slots.spec.ts` |
| A portal's template holds one wrapper element | `slot_html/2`, in `slots_test.exs` |

## Planted failures

Each was planted in Chromium, turned the suite red, and was removed.

| Plant | What failed |
|---|---|
| The observer does not wait for a lock | 5 cases of `stream-locks.spec.ts`: one delete, a delete of every row, a reset, a reset that keeps a row, an insert then a reset |
| The observer never asks for a read | 4 cases: the two that empty a stream in `streams.spec.ts` and two in `stream-locks.spec.ts` |
| One store update per prop, so rows and attributes are applied apart | "a prop and a stream that change in one render arrive in one state": three states that the server never had |
| `<gz-slot>` is parked instead of LiveView's node | 4 cases, among them hide and show, and `GZ416` |
| The server render ignores the rows | 2 cases of `server-rendered.spec.ts` |

## Not covered by a test

- `stream_async`, a stream or a slot in a LiveComponent, nested and sticky LiveViews, and `phx-remove` or `JS`
  transitions on rows or slot content.
- A slot that the server adds or removes while a form around it is locked. By reading the code, an added slot's
  content would show at the end of the island until the unlock.
- Two places for a slot through Solid's `children()` helper, which calls the slot once: `GZ416` is not logged.
- Focus across a reorder in an engine without `moveBefore`. The reorder test asserts node identity.
- A stream of an Ash resource in a browser.
- The island's own event in flight while its stream changes, which spike B ran.
- Memory, compressed sockets, the cost in Firefox and WebKit, Safari itself and mobile browsers.
- The development bundle, except that `/streams`, `/slots` and their server-rendered pages open and update
  without a warning.

## Open risks for phase 5

- **Stream rows.** `render(batch)` takes `rows: {prop: [{id, row}]}`. The plug reads them for each `data-r-<prop>`
  of a host: the children with `data-row` of the element with that id. Without them hydration does not match.
- **Slot templates.** The server render writes an empty `<gz-slot data-slot="name">` where the component places a
  slot. The plug must put the content of the template `<id>-<name>` into it, with the wrapper and its id. An
  empty one hydrates too, and the runtime then copies the template. The test plug finds templates with a regular
  expression, which breaks on a template inside a slot. Do not copy it.
- **Islands in slots.** Their hosts are inside templates, which LazyHTML does not search. They render in the
  browser today. To render one, the plug would fill the host in the copy that it puts into `<gz-slot>`, not in
  the template. A stream of such an island has its container and rows inside the template too.
- **A slot that the server render does not place**, such as one behind a `<Show>` that is false, stays in its
  template. The browser copies it into a hidden element.
- **Hydration keys.** A component must place its slots at the same points on the server and in the browser.
- **Size.** A server-rendered stream sends its rows twice: 3.1 MB for 10,000 rows.

## Cost of a stream

Measured once, on an Apple M4 Max, with Chromium 161, the production bundle and LiveView 1.2.18. Rows have an
`id` and about 60 characters of text. Each figure is compared with a native stream of the same rows on the same
page of the test application.

| | 1,000 rows | 10,000 rows | Method |
|---|---|---|---|
| Dead render, native stream | 86 KiB (6.8 gzip) | 850 KiB (56 gzip) | Bytes of the whole HTTP response; gzip by Node's `gzipSync` |
| Dead render, island without server rendering | 155 KiB (10 gzip) | 1,553 KiB (87 gzip) | Same |
| Dead render, island server-rendered | 307 KiB (20 gzip) | 3,093 KiB (173 gzip) | Same, through the test SSR plug |
| Island's first read of the container | 0.9 ms (0.8 to 1.0) | 7.7 ms (7.6 to 8.3) | `performance.now()` around the read, in a build made for this; median of 7 loads |
| Read after one insert | 0.1 ms (0.1 to 0.2) | 1.1 ms (1.0 to 1.3) | Same, over every read after an insert |
| One insert, native stream | 0.5 ms (0.3 to 1.4) | 2.9 ms (2.6 to 5.2) | From the socket's `diff` message to the return of its handler; 7 loads of 5 inserts at index 0, native and island loads alternating; median |
| One insert, island | 1.7 ms (1.3 to 3.6) | 13.1 ms (11.1 to 17.9) | Same. It covers LiveView's patch, the read, `reconcile` and Solid's DOM update, and not layout or paint |

The island's time grows with the rows and not with the change: the read, the keyed `reconcile` and `<For>` each
walk the whole list. No number is unusable, so nothing was optimised. The docs advise: keep a stream that feeds
an island to a few thousand rows.
