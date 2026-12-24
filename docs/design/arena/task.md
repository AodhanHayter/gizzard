# Task: design Gizzard's core

## Goal
The operator is building **Gizzard**, an Elixir library that embeds SolidJS 2 components ("islands") in Phoenix LiveView. It must match the functionality of live_solidjs (the published 0.0.1 plus its unmerged 0.0.2 branch) with a far better implementation. The operator's words: be radical about how good the user experience is; it should extend LiveView in a way that empowers its use; it should feel natural to extend LiveView with Gizzard; use the most innovative Elixir features to make it developer- and agent-friendly; give users amazing client-side experiences while still leveraging Elixir, Phoenix and the Ash Framework.

You are producing a **design document**, not code: the shape of the library that implementation will follow.

## Fixed decisions (do not reopen)
- Elixir 1.20 / OTP 28 only. Phoenix LiveView 1.2+. Solid 2.x only (`solid-js`, `@solidjs/web`). Vite is required (`@solidjs/vite-plugin`, likely through `phoenix_vite`).
- Feature target: the combined live_solidjs set, meeting the intended behaviour where the original is broken.
- Hydration: islands hydrate before `liveSocket.connect()`, through a self-starting custom element, per the experiment below.

## Grounding (read before designing; cite it)
- /Users/aodhan/development/gizzard/docs/research/README.md : synthesis of six research reports. Start here.
- /Users/aodhan/development/gizzard/docs/research/experiments/hydration.md : the hydration experiment and markup contract.
- /Users/aodhan/development/gizzard/docs/research/prior-art/live_solidjs.md : section 10 is the 150-item feature-parity checklist; sections 9 and 12 list what to fix.
- /Users/aodhan/development/gizzard/docs/research/prior-art/elixir-landscape.md : Elixir 1.20 type checks, LiveView extension points, `attr` emission experiment (E1), typed event experiment (E2), Ash encoding and forms, TypeScript generation, agent tooling.
- /Users/aodhan/development/gizzard/docs/research/prior-art/client-landscape.md : Solid 2 primitives, stores and `reconcile`, island isolation, the LiveView JS client, build tooling, SSR runtimes.
- /Users/aodhan/development/gizzard/docs/research/prior-art/{live_vue,live_react,live_svelte}.md : what the sibling libraries do well and badly; each ends with ranked ideas.
- /Users/aodhan/development/gizzard-proto/hydration : the throwaway prototype (lib/proto.ex, assets/app.jsx). Reference only.
- Source clones for checking facts: /Users/aodhan/development/prior-art/{live_solidjs,live_vue,live_react,live_svelte}. Dependencies are not vendored; use `gh`, `curl` hexdocs or raw GitHub when you need LiveView, Solid or Ash source.
- The Gizzard repo itself (/Users/aodhan/development/gizzard) is an empty Mix library skeleton. Do not write into it.

## What the document must contain
1. **The experience, shown first.** A complete worked example a user would write, end to end, with real code: declaring a component, the Solid `.tsx` file, calling it from HEEx in a LiveView, sending an event from Solid to the server and from the server to Solid, a stream or list prop, a form (Ecto or AshPhoenix), and what the generated TypeScript looks like. Then the same for the failure cases: show the exact compiler warning or error text a user sees for a misspelt prop, a wrong prop type, an unknown component, an unhandled event, an unencodable struct.
2. **Where the single source of truth lives, and why.** Options include an Elixir declaration module, declarations derived from the `.tsx` file's types, colocated components inside HEEx or a sigil, or a combination. Pick one primary path. Say what is generated from it, when (compile, Vite, mix task), and how the two sides stay in sync and are checked in CI.
3. **Public API surface.** Every Elixir module, macro, function component, mix task and config key; every JS/TS export, hook/primitive, Vite plugin option. Signatures and one-line contracts. Mark each as core or later.
4. **Module map and state ownership.** A table: module | responsibility | state it owns | who may call it. Name the owner of each piece of state: last-sent props, payload version, the island's store, the Solid root, the LiveView hook, the component registry, SSR runtime, stream state, form state, upload state.
5. **Wire protocol.** The exact markup and payload format: attributes on the host element, the props envelope (version, base, snapshot or patch), how updates travel (attribute vs `push_event` vs other) and why, resync, streams, events and replies, JS commands, slots. Include the failure handling for a lost or out-of-order update.
6. **Encoding.** How Elixir values become JSON safely: the allow-list rule, built-in types, Ecto schemas, Ash resources (public fields, `Ash.NotLoaded`, `Ash.ForbiddenField`, calculations, aggregates, pagination), `Phoenix.HTML.Form` and `AshPhoenix.Form`, `AsyncResult`, uploads, `%JS{}`; and how the same rule covers props, pushed events and SSR.
7. **Client runtime.** How an island starts, updates, isolates errors and loading, shares context, talks to LiveView (`useLive…` primitives), handles forms, uploads, streams, navigation/links, lazy loading, optimistic updates, and stops. Use Solid 2 idioms; cite the client-landscape report for each.
8. **Server rendering.** Adapter boundary, when SSR runs and when it must not, failure policy, how the dead-render props and render id are produced.
9. **Tooling and agent experience.** Installer, Vite plugin, `doctor`, usage rules, introspection, error message standard, test helpers (without and with a browser), docs that cannot drift.
10. **Parity map.** A table mapping each group of the live_solidjs parity checklist (section 10 of that report) to where it lands in this design and in which delivery phase. Call out anything you would deliberately not carry over, and why.
11. **Delivery plan.** Phases ordered riskiest-first, each an independently verifiable unit with its check. Place the remaining experiments from the synthesis (lost updates under a locked form, change tracking for computed props, colocated `.tsx`, memory cost of kept props, SSR runtime choice, Ash on current versions) at the point where the design depends on them.
12. **Rationale.** For each major choice: the alternatives you considered, what you rejected and why, and which claims are verified by the research versus assumed (label assumptions `NEEDS SPIKE`).

## Constraints on the design
- Each piece of state has one owner. Each task has one way to do it. Callers need to know as little as possible.
- Prefer building on LiveView's public extension points over private APIs; where a private API is unavoidable, say so and say how it is guarded.
- The core must stay small. If a feature can be a later layer on a stable core, design the core so it can be, and defer it.
- No speculative configurability. An option exists only if the research shows users need it.
- Be concrete. Real code in every section. No marketing language.

## Output
Write exactly one file: the path given in your kickoff. Target 700-1100 lines of Markdown. Do not write anywhere else. Do not commit. End the file with a `## Rationale` section as item 12 describes.

## Final reply
`PASS`, `ISSUES` or `BLOCKED`; the output path; the primary source-of-truth choice in two sentences; the five decisions you are least sure of.
