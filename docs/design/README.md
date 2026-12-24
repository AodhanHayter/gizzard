# Gizzard design

| Document | What it is |
|---|---|
| [core.md](core.md) | The current design, revised after phase 0. Its section 11 gives the verdict of each spike and links to the experiment records |
| [arena/task.md](arena/task.md) | The brief both candidates received |
| [arena/candidate-1.md](arena/candidate-1.md) | Candidate 1, by Claude Opus. The base of `core.md` |
| [arena/candidate-2.md](arena/candidate-2.md) | Candidate 2, by GPT-6.3 Astra |
| [arena/rubric.md](arena/rubric.md), [arena/judge.md](arena/judge.md) | The rubric, written before the candidates ran, and the independent judge's scores and findings |

## How core.md was made

Two models wrote competing designs from the same brief on 2026-12-24. A judge scored both against a rubric the candidates did not see. The lead agent read both in full, chose a base and folded in parts of the other.

### The two shapes

| Question | Candidate 1 | Candidate 2 |
|---|---|---|
| Declaration | Extends LiveView's `attr`, adds `event`, `push`, `solid` | A new `island ... do prop ... end` block |
| Prop updates | One `data-p-*` attribute per prop. LiveView's diff decides what is sent. The value is always complete | One attribute holding a versioned snapshot, assembled from separately diffed cells |
| Server state per island | None | Encoded cells, epoch and version, kept in an internal LiveComponent |
| Events to the server | `on_remove="remove_item"`, handled in `handle_event/3` | Generated handler names, bound with `use Gizzard.Events`, payloads validated before dispatch |
| Forms | LiveView owns the `<form>`; Solid renders controls joined by the `form` attribute | A client form session with edit numbers and acknowledgements |
| Slots | `<.portal>` into the island; LiveView keeps patching them | HTML strings |
| SSR | A plug that fills islands in the finished response | Inside the component, gated by a request-scoped flag |
| Allow-list | The declared type names the fields | A `Gizzard.Encoder` protocol with mandatory `only:` |

### The verdicts disagree

The judge scored candidate 2 at 26 of 30 and candidate 1 at 21, and recommended candidate 2 as the base: its invariants are explicit, and its extra machinery is easier to remove than missing guarantees are to add.

The lead agent chose candidate 1 as the base, for three reasons.

1. **The owner's stated priority is that Gizzard feels like a natural extension of LiveView.** The judge gave candidate 1 the only 5 for native feel.
2. **Candidate 1 removes the parts where the family's bugs live.** The research traced most defects in the four libraries to machinery rebuilt beside LiveView: patch protocols, form engines, stream decoders. Candidate 2 rebuilds a smaller version of three of them.
3. **The contested point is empirical, and both documents say so.** Candidate 2's snapshot also travels in a DOM attribute, so its version number protects against a failure that in-order delivery within one LiveView should not produce. The judge itself asks that the retained cells and the internal LiveComponent be "conditional on the P1 memory and transport results". Spike A measures both designs side by side, and candidate 2's envelope is candidate 1's stated fallback.

Two sources of bias are possible. The judge is the same model that wrote candidate 2. The lead agent is from the same vendor as candidate 1's author. The spikes are there so that neither opinion decides.

**What spike A measured.** Both wires kept the client equal to the server in all 11 lock, rejoin and crash scenarios, in 1,200 random comparisons and in 120 rounds under a lock. A full snapshot with no version passed the same checks, so the version number never changed an outcome. For one scalar beside a 1,000-row list, candidate 1 sent 63 bytes and candidate 2 sent 110. For one field of one row, they sent 143,458 and 143,504. Candidate 2 kept 73,421 bytes of off-heap binary per LiveView with 1,000 rows, and candidate 1 kept 7. Candidate 2 is better in two cases: it sent 122 bytes where candidate 1 sent 698 for a scalar in a spread, and it does not resend a computed prop whose result is unchanged. The base stays candidate 1, with no version on the wire. The method is in the [experiment record](../research/experiments/wire-and-macros.md).

### What was taken from candidate 2 and the judge

Marked **[graft]** in `core.md`:

- A contract digest on each host, so a stale browser bundle is refused with a clear error.
- `pushEventTo` results normalised to one reply or a rejection.
- Stable diagnostic codes and machine-readable `doctor` output.
- `connect()` in a `finally` block; an island that misses hydration is cleared before it is client-rendered.
- `generation()` on the live context, so an island can tell that the server side is new.
- A second pass of the walker over custom type output and `%JS{}` operations; shapes on Ash resources checked against public fields.
- Hidden form inputs limited to the allow-list.
- A structural HTML parse in the SSR plug in place of a text scan.
- `gz-ready` as a plain attribute, because LiveView strips unknown `data-*` attributes from ignored elements.
- Spike E, for the macro arrangement, and a side-by-side measurement against candidate 2's wire in spike A.

### What was not taken, and why

| From candidate 2 | Reason |
|---|---|
| `use Gizzard.Events` with generated handler names | A second way to write event handlers. Its compile-time check for an unhandled event is real value, so it stays an open question in `core.md` section 12 |
| `gz_diff`, `gz_debug`, `once:` | Options with no failure they prevent in this design |
| The client form session | Deferred until the phase 6 spike shows whether native form ownership works from an island |
| `$event` substitution into JS commands | It depends on LiveView's opaque command encoding |

### Open for the owner

- The list of live_solidjs behaviours that `core.md` section 10 deliberately does not carry over.
- The four questions in `core.md` section 12 and two of the three added there by the graft. Spike A answered the third, on the payload version.
