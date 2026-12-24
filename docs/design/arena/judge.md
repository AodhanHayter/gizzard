**Review** [[Qualify]] Independent assessment against the task, rubric, six research reports and hydration experiment. I also checked relevant LiveView 1.2.18 and Solid 2 source in the prototype.

## 1. Scores

| Criterion | candidate 1 | Evidence |
|---|---:|---|
| Native feel | 5/5 | §§1.1–1.4: familiar `attr`, `slot`, imported function components and ordinary `handle_event/3`. No socket prop or view registration. |
| One declaration, many checks | 3/5 | §§1.7, 2: strong HEEx and generated TS integration, but a wired event with no handler still crashes at runtime. Incoming payloads are unchecked. |
| Correct by construction | 2/5 | §§4.2, 5.3–5.4, 6: complete attributes avoid the demonstrated delta bug, but there is no version, stale-update rejection or explicit resync. Encoding has gaps. |
| State ownership and size | 4/5 | §4: remarkably little additional state. Native streams and forms reduce duplication, but the proposed first release includes almost every subsystem. |
| Parity and phasing | 3/5 | §§10–11: excellent early experiments, but several checklist groups claim functionality the API omits or deliberately removes. |
| Developer and agent experience | 4/5 | §§1.7, 9: actionable diagnostics, introspection, executable documentation and installer checks. Less complete drift detection and test coverage. |
| **Total** | **21/30** | |

| Criterion | candidate 2 | Evidence |
|---|---:|---|
| Native feel | 4/5 | §§1–3: ordinary HEEx and no socket prop. Explicit event binding and generated handler names add concepts beyond LiveView. |
| One declaration, many checks | 4/5 | §§1–3, 5: generated attributes, guarded senders, typed bidirectional events, validated dispatch and CI drift checks. Missing binding remains a hole. |
| Correct by construction | 4/5 | §§5–8: versioned snapshots, owned encoded base, explicit recovery, recursive projection and faithful hydration. Some recovery and ordering details remain unsettled. |
| State ownership and size | 4/5 | §4: unusually clear separation of authoritative state, derived copies and lifetimes. More machinery than necessary in the initial core. |
| Parity and phasing | 5/5 | §§10–11: comprehensive functional mapping, explicit deviations, measurable experiments and independently checkable phases. |
| Developer and agent experience | 5/5 | §§1, 2, 9: coded diagnostics, machine-readable introspection, read-only generation checks, negative fixtures and installed-package browser tests. |
| **Total** | **26/30** | |

## 2. Technical findings

**Evidence key:** H = hydration experiment; E = elixir-landscape; C = client-landscape; S = live_solidjs; V = live_vue; R = live_react; L = live_svelte.

**Both candidates**

- **Locked forms:** L §5.3 demonstrated lost *deltas*, not lost complete state, using LiveView 1.1.25 in jsdom. Neither design repeats that exact mistake. Neither has proved its replacement in a LiveView 1.2 browser. Both correctly schedule that experiment.
- **Diff base:** Both avoid using `__changed__` values as previous props, consistent with E §2.2, V §7.1 and R §7.1. Only candidate 2 retains the actual previously emitted encoded values.
- **Hydration:** Both adopt the correct pre-connect custom element, dead-render props, plain `ssr` marker, matching render ID and move-safe disposal. H establishes those mechanisms, not either complete proposed implementation.
- **Streams:** Both use native hidden stream containers rather than private `LiveStream` fields. This is a promising experiment, not established behaviour. Both label it accordingly.
- **Isolation:** Both correctly require per-island error/loading boundaries and flushing. C §2.4 establishes why these are necessary.

**candidate 1 — contradictions and missing invariants**

- **§4.2:** LiveView change tracking does not own “last-sent props.” E §§2.2–2.3 distinguish changed source assigns from retained encoded values. The design has no server-side historical prop owner.
- **§§5.3–5.4:** Complete attributes survive coalescing *if the final DOM contains every current value*. This does not establish that updates cannot arrive out of order or that skipped final callbacks repair themselves. There is no high-water mark or recovery request.
- **§5.4:** Keeping the last good value after malformed JSON can leave an island indefinitely stale. An unchanged prop need not be sent again.
- **§§2.2, 10:** “Only changed props” is too strong. Computed expressions can be recomputed and resent despite equal results. Dynamic spreads disable normal attribute tracking (E §2.2). The phase 0 experiment acknowledges part of this.
- **§5.6:** `pushEventTo` does not have `pushEvent`'s reply contract. It resolves an array of settled results (C §4.2). A rejected target can therefore appear successful to the proposed typed callback and optimistic action.
- **§§1.2, 5.6:** A successful push does not guarantee visible server state if a separate ancestor remains locked. The optimistic overlay can disappear before the authoritative row changes.
- **§6:** Plain JSON encoding of `%JS{}` is not recursive allow-list enforcement. LiveView's `JS.to_encodable/1` returns its operations, including caller-provided nested values. Custom `Gizzard.Type.encode/1` output likewise lacks a mandatory second validation pass.
- **§§3.2, 6.1:** A structural map type accepts any struct. Without Ash detection before generic projection, this provides a route around the public-field restriction. Bare Ash resources also expose newly added public attributes automatically.
- **§6.1:** Raising for `Ash.NotLoaded` differs from E §5.3's omission recommendation. It is fail-closed, not a leak. Exposing keyset cursors without qualification ignores E §5.4's warning about embedded sort values.
- **§§6.2, 7.5:** The form allow-list does not govern every hidden input rendered by the companion form. E §5.1 identifies primary keys and structural fields that require explicit handling.
- **§8:** `renderToString` cannot generally promise a loading fallback for async reads. C §2.6 and Solid's server implementation explicitly describe serialization failures.
- **§§7.1–7.2:** The timeout promises eventual client rendering, but `start()` selects hydration solely from `ssr`. Without explicitly consuming that marker and clearing stale HTML on timeout, this risks H's silent late-hydration failure.
- **§9.6:** `data-ready` is vulnerable to removal by LiveView's ignored-element attribute merge. H demonstrates this exact class of failure for `data-ssr`.
- **§10:** Unchanged attributes are not send-once semantics. The public API also omits portions of items 37–40, 82–96, 103–107, 135–136, 143 and 147–148. Native submission is not equivalent to a typed reply and reset.

**candidate 1 — unlabelled assumptions requiring NEEDS SPIKE**

- **§§1.1, 2.2:** Replacing `attr` while preserving ordinary declarations, macro accumulation and native diagnostics. E1 established emitted attributes, not this extended macro arrangement.
- **§§1.5, 3.4, 7.2:** The generated registry shows loaders but no list-key metadata, event schemas or other runtime contract information that the runtime expects. Its TS compatibility guarantee needs negative fixtures.
- **§§5.5, 7.4:** Reading every companion atomically from the first hook callback, including component-only patches and removals, is stronger than C §4.1 establishes.
- **§§5.6, 7.1:** Pre-join event buffering, lazy subscription delivery and cancellation after removal or reconnect lack a defined owner and demonstrated ordering.
- **§§7.2, 7.5:** Warning about missing list keys does not prevent wrong-row state reuse (C §2.2). A loading class and focus alone do not establish edit ordering or reactive form-error updates (S §12.4, L §5.10).
- **§8:** The HTML scanner's safety claim is unsupported. Comments, script contents and templates can contain apparent host tags without being active islands. The broader plug hydration spike does not establish parser correctness.

**candidate 2 — contradictions and missing invariants**

- **§5:** The versioned snapshot is sound for coalesced DOM updates. However, a higher version assembled from an incomplete Phoenix diff cache can still contain stale cells. The document correctly distinguishes this from DOM loss; `gz:sync` cannot repair that cache.
- **§5:** A missed final callback is described as repairable, but no independent trigger guarantees the reread. Versioning detects neither perpetual silence nor an unnoticed final omission.
- **§§4–5:** An unfamiliar epoch must be accepted only through an authenticated lifecycle transition, not merely because it is absent from the retired set. The design does not specify that transition precisely enough.
- **§§1–2, 5:** `GZ202` checks handlers only when the view declares its binding. Omitting `use Gizzard.Events` entirely bypasses the check. A missing binding is called an installation error without specifying detection.
- **§§2, 5:** If the generated `on_mount` registration occurs in the described `@before_compile` callback, it is too late. LiveView's own earlier callback has already collected mount hooks (`phoenix_live_view.ex:451–459`). Register during `use`; validate handlers later.
- **§§5–6:** The recursive encoder is substantially stronger. Its guarantee appropriately excludes unrelated application calls to Phoenix APIs. However, trusted slot HTML remains a separate security boundary, not data protected by the projection walker.
- **§§3, 7:** Upload methods accept `File[]`, while LiveView 1.2.18's hook signatures accept `FileList`. The conversion is unspecified. Untargeted `upload` searches the view, not the located form, and rejects duplicate matching inputs.
- **§§4, 7:** The form cell revision is essential to avoiding S §12.4, but neither the ownership table nor the envelope defines its owner or how an individual revision is derived.
- **§8:** The HTTP marker distinguishes render contexts, but its cleanup on exceptional paths is unresolved. This is correctly labelled as a spike, not an established guarantee.

**candidate 2 — unlabelled assumptions requiring NEEDS SPIKE**

- **§§2–3:** Generated TS compatibility, collision handling, manifest replacement and stale-chunk rejection need fixtures beyond E1–E3. A matching manifest digest alone cannot prove an independently cached implementation matches it.
- **§5:** Combining `attributeChangedCallback` with asynchronous stream observation into one atomic store update requires an explicit scheduling rule. The stream-lock spike does not establish that ordinary props and rows cannot tear.
- **§5:** `$event` substitution depends on LiveView's opaque JS operation representation. Guarded fixtures are sensible; compatibility of the complete substitution and execution path remains unproved.
- **§§5, 7:** Identical SSR/client slot wrappers, reactive slot deletion and preservation of delegated behaviour require browser verification. H explicitly did not test slot behaviour.
- **§7:** Validation acknowledgements correlated using edit numbers and inferred cell revisions need delayed, unchanged-value and reconnect cases. Only the locked acknowledgement case is expressly labelled.
- **§§7–8:** Per-island SSR failure isolation is conditional on the eagerly loaded server registry surviving a throwing module import. A module-level failure can prevent the entire registry from loading.
- **§11:** Moving a stream companion outside a lock with a portal is an additional unverified fallback. H and C §4.6 do not establish it.

## 3. Three strongest distinctive ideas

**candidate 1**

1. **Native declarations (§§1–2):** Preserve `attr`, `slot`, imported components and ordinary LiveView event names instead of teaching a second application programming model.
2. **Response-level SSR (§8):** Batch a page's islands from the actual dead-render output. This eliminates connection detection and guarantees a single source for serialized SSR inputs, provided extraction is reliable.
3. **Native form ownership (§7.5):** Let Phoenix own the actual form, hidden inputs, recovery, locking and uploads. Solid supplies controls through standard HTML form association.

**candidate 2**

1. **Versioned reconstructed snapshots (§5):** Let LiveView transport changed cells while presenting Solid with complete, independently readable snapshots. Explicit epochs, recovery and stale rejection make the invariant inspectable.
2. **Closed event dispatch (§§2, 5–6):** Generate handler checks, validated incoming payloads, typed replies and scoped pushes from one contract, with recursive projection at every library-owned boundary.
3. **Executable delivery criteria (§§9–11):** Measure actual frames separately from DOM state, test memory after disposal, exercise production releases and prevent generation from repairing stale CI inputs.

## 4. Recommendation

**Base:** **candidate 2.** Its invariants are more explicit, its failure modes are better bounded, and a maintainer can add functionality without inventing new ownership rules. Its extra machinery is easier to remove than candidate 1's missing correctness guarantees are to retrofit.

**Graft from candidate 1**

- Adopt the familiar declaration vocabulary and conventional component paths, while retaining candidate 2's normalized contract and validated dispatch.
- Evaluate native external form controls before committing to a second form engine. Keep explicit edit tracking, typed submissions and reply semantics where native forms cannot provide them.
- Prototype batched HTTP SSR against the existing hydration scenarios. Use structural HTML parsing or explicit generated markers, not a substring scanner.
- Keep portal-backed LiveView-owned slots as a later experiment, with candidate 2's restricted UTF-8 slots as the dependable starting point.

**Cut or change in candidate 2**

- Keep the versioned snapshot contract. Make retained cells and the internal LiveComponent conditional on the P1 memory and transport results, not architectural commitments.
- Specify epoch admission, final-state rereading, atomic stream/prop application and form revision ownership before freezing the wire.
- Register event hooks during `use`, detect omitted bindings, and normalize targeted replies and upload inputs.
- Defer `gz_diff`, `gz_debug`, send-once behaviour, command substitution and shared providers until the basic lifecycle is proven. Preserve them as parity obligations.
- Replace request-process marking if the batched SSR experiment succeeds. Otherwise require exception-safe cleanup.
- Keep one recursive projection rule, including commands, custom encoder results, recovery replies and permitted hidden form fields.

**Limits:** Read-only design review. Neither implementation exists, so the proposed browser, compiler and memory experiments remain outstanding.
