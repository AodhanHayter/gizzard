# Experiment: one attribute per prop, and `attr` as the declaration word

Run on 2026-12-24. This is spikes A and E of the [core design](../../design/core.md#11-delivery-plan). It answers experiments 2, 3 and 5 in the [research synthesis](../README.md#experiments-to-run-before-design-is-fixed). The lead agent reran the checks on 2026-12-24 and they agreed with the report: `spike-a.mjs locks property` was green and the macro `check.exs` was green.

## Question

- **Spike A.** Does one `data-p-<prop>` attribute per prop keep the client equal to the server, and what does it send? How does it compare with candidate 2's wire?
- **Spike E.** Can `use Gizzard` replace LiveView's `attr`, and do the native compiler messages of the design appear?

## Answer

Keep one attribute per prop, with no version number. Keep `attr`.

| Claim | Result |
|---|---|
| The client equals the server after locks, rejoins, crashes and random changes | Verified, for this wire and for candidate 2's |
| A frame holds only the changed attributes | True for assigns, nested fields, wrapping components, `:for`, LiveComponents and slots. False for a spread, and for a computed prop whose result did not change |
| LiveView sends only the changed cell of a multi-part attribute (candidate 2) | Verified |
| A version number is needed | No. A full snapshot with no version passed every check that candidate 2 passed |
| `use Gizzard` can replace `attr`, and the native messages appear | Verified, with small differences in the text. The fallback macro was not built |

## Evidence for spike A

A Playwright script drove Chromium 151 against four wires. `attr` is the design. `cells` is candidate 2: one versioned attribute, with encoded cells kept in a LiveComponent. `snap` is a full snapshot with no version. `delta` is a planted failure that sends only the change, as live_svelte does.

Versions: Elixir 1.20.5, OTP 28, phoenix 1.8.19, phoenix_live_view 1.2.18, solid-js 2.0.6, vite 8.4.6.

| Check | `attr` | `cells` | `snap` | `delta` |
|---|---|---|---|---|
| 5 scenarios that only lock a form | Equal | Equal | Equal | Data lost in all 5 |
| 6 other scenarios: the island's own push, rejoin, crash, with and without a lock | Equal | Equal | Equal | Equal |
| Random changes, strict: 3 seeds of 400 comparisons, inside the browser as each patch is applied | 0 wrong | 0 wrong | 0 wrong | 0 wrong |
| Random changes under a form lock: 3 seeds of 40 rounds | 0 wrong | 0 wrong | 0 wrong | 104 wrong |

A second planted failure, a client that ignores one prop, gave 293 wrong of 400 strict comparisons.

Bytes are the UTF-8 length of one uncompressed WebSocket text frame. The 1,000-row figures are medians of 10, and the others are one frame.

| Server change | `attr` | `cells` | `snap` |
|---|---|---|---|
| One scalar, 1,000-row list beside it | 63 | 110 | 143,721 |
| One field of one row in that list | 143,458 | 143,504 | 143,717 |
| One scalar, 3 rows, passed with `{@props}` | 698, every prop | 122 | 809 |
| A row that `Enum.filter(@items, ..)` drops, 3 rows | 773, with the unchanged filtered list | 529 | 1,023 |
| The same rows again, as new terms | no frame | no frame | no frame |

- HTML escaping makes the 1,000-row list 1.95 times larger: 73,404 bytes of JSON, 143,458 in the frame. Raw deflate at level 6 brought that frame to 6,461 bytes. The rows are synthetic and repetitive, so real data will compress less.
- `attr` ran the encoder once per changed prop. `cells` ran it for all 7 props on every change.

Memory was read from 100 real LiveView processes with 1,000 rows each, after three forced collections, in 5 interleaved runs. Figures are medians in bytes.

| | Heap per LiveView | Off-heap binary per LiveView | Binary in the VM per session |
|---|---|---|---|
| No island | 230,616 | 8 | 8,613 |
| `attr` | 230,616 | 7 | 8,983 |
| `cells` | 230,696 | 73,421 | 82,535 |
| `snap` | 230,616 | 7 | 8,803 |

`cells` adds the encoded list, 7.3 MB for 100 sessions. The figure matches the length of the JSON to within 17 bytes.

## Evidence for spike E

`elixir check.exs` compiled 28 call sites, one per file, and compared the compiler's output. Nine more cases, which stop the build or run code, were compiled alone.

| Mistake | Printed |
|---|---|
| Misspelt prop, missing prop, wrong literal type, value outside `values:`, missing `on_*` | The words of the design. A misspelt prop gives two warnings, in either order |
| Wrong push payload, as a literal or through a variable, a guard or another function | A type warning. The expected types are a numbered list, one per `push` |
| Unknown push name | The same type warning, with the name marked |
| Unknown component | `or for it to be imported`, with the caret at `end` and not at the tag |
| Unknown slot; mistakes in an ordinary component between two islands | The usual LiveView warnings |

These stay silent:

- a push payload with an extra key, because map patterns are open
- a payload whose type the checker does not know, such as `String.length(name)`, `socket.assigns.count` or params
- a missing required prop when the call has a spread, as LiveView documents
- a literal plain map given to a `{Mod, fields}` prop, because that type is lowered to `:map`

## What a real implementation must handle

- **Pass props by name.** A spread sets `__changed__: nil`, which turns change tracking off for the whole call (`lib/phoenix_live_view/engine.ex:845`).
- **An island inside a locked form is frozen.** No prop change shows until the form's acknowledgement.
- **Events overtake props under a lock.** `push_event` arrives while the row it names is held back. An awaited `props.on_remove()` can resolve while the removed row is still in `items`. LiveView dispatches events after the patch, whether or not the patch reached the page (`view.ts:1022`).
- **Lower `{Mod, fields}` to `:map`.** For a required struct attr LiveView puts a pattern in the function head (`lib/phoenix_component/declarative.ex:590-603`), so a wrong value raises `FunctionClauseError` before Gizzard can explain it.
- **Lower `{:nullable, t}` to `:any`,** or a correct `note={nil}` warns.
- **Read `assigns[:name]`.** An attr with neither `required` nor `default` has no key, and LiveView refuses `default: nil` beside `values:`.
- **`solid` must read the declaration when the module body runs,** or types held in module attributes are lost.
- **The module that defines `solid` needs `use Phoenix.Component` itself,** or the quoted `def` is Kernel's.
- **Names must be lowercase.** The browser parses `data-p-firstName` as `data-p-firstname`.

## Not observed

- CPU time of encoding and parsing. Only encoder runs were counted.
- Compressed sockets. The deflated sizes come from compressing captured frames one by one.
- The optimistic row coming back under a lock. It is inferred from the promise that resolves early.
- Any fix for early promises and pushes.
- A versioned envelope through `push_event`. Candidate 2's envelope ran in an attribute.
- Server rendering, slots, streams, and forms joined by the `form` attribute.
- `{:stream, _}`, `{:form, _}`, `{:async, _}`, `:upload`, Ash resources and `reply_*` in the macros.
- The effect of a catch-all clause in `push_*`. That it would silence the type checks is inferred.
- Lists of objects without an `id`, and the `key:` option.
- Memory before garbage collection, and with rows loaded from a database.
- Firefox, Safari, the production bundle, and live navigation.

## The prototype

Throwaway code, kept outside this repository at `/Users/aodhan/development/gizzard-proto/spike-wire`, commit `a4c732a`. Its `RESULTS.md` holds the full tables and `macro/output.txt` the compiler's own output. Its `README.md` gives the commands to rerun the checks.
