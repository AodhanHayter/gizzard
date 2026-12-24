# Rubric (picker and judge only; candidates do not see this)
Score each 1-5 with one line of evidence from the candidate.
1. Native feel: using Gizzard in a LiveView reads like ordinary HEEx and function components; few new concepts; nothing like a required `socket` prop; a Phoenix developer or an AI agent could guess the API.
2. One declaration, many checks: a single source of truth for a component's props, events and slots yields compile-time call-site checks, generated TypeScript types and typed events in both directions, and every such claim is backed by cited research evidence or flagged as needing a spike.
3. Correct by construction: versioned self-describing payloads with resync, a diff base the library owns (never `__changed__` values), an allow-list encoder on every path including Ash data, the hydration contract from the experiment, per-island isolation, prompt disposal.
4. State ownership and size: every piece of state has exactly one named owner; module boundaries are few and small; the core is small enough to hold in one's head; no speculative layers.
5. Parity and phasing: every group of the 150-item parity checklist (rendering, props, events, streams, slots, navigation, forms, uploads, SSR, tooling, testing, 0.0.2 extras) has a place in the design, and delivery is ordered riskiest-first in units that each end in a check.
6. Developer and agent experience beyond the API: error messages that state the fix, introspection, installer and doctor, docs that cannot drift, testing helpers.
