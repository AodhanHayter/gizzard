# Phase 3 notes

Phase 3 made islands talk: `event` with typed replies, `push` to one island, JS commands as props, `Link`, the
full `useLive()`, and `Gizzard.Test.emit/3` and `assert_push/3`. This file records the measurement that the
design asked for, where the code differs from [core.md](core.md), what the design left open, what no test
covers, and what phase 4 should watch.

## Ordering under a lock

Measured before events were built, on `/order` of the test application: an island beside a button whose hook
pushes an event, inside a `<form phx-change>`. The event takes 300 ms on the server and the form's change
500 ms, and the test types in the form while the event is unanswered. `test/browser/order.spec.ts` keeps the
measurement and fails if an order changes. LiveView 1.2.18, one run on an Apple M4 Max, times from the push:

| Browser | Without a lock | Under a locked form |
|---|---|---|
| Chromium | push 0, props 303, server push 303, reply 303 | push 0, server push 303, reply 303, props 804, unlock 804 |
| Firefox | push 0, props 305, server push 305, reply 305 | push 0, server push 302, reply 302, props 804, unlock 804 |
| WebKit | push 0, props 304, server push 304, reply 304 | push 0, server push 304, reply 304, props 804, unlock 805 |

The times are the two server sleeps and nothing else. Only their order matters.

Without a lock, one server message applies the props, then dispatches the server push, then resolves the
promise. Under a lock the props wait for the form's acknowledgement, and the push and the reply do not.

Section 5.6 of the design inferred that an optimistic row would then come back until the unlock. That is so: a
runtime that does not wait fails `optimistic.spec.ts` inside a locked form and nowhere else.

### Decision

**An event's promise resolves after the props of the same reply are in the island, also under a lock**, the
brief's choice (a). After the reply, the runtime looks for a `phx-*-loading` class on the elements between the
island and its LiveView's root and, while there is one, waits (`assets/client-events.ts`, `applied`). It uses
what LiveView documents in its guide "Syncing changes": an element that pushed an event keeps a loading class
until every event is acknowledged, and the changes to a form are shown only then. The guide does not say that
the changes are in the page before the class is gone. The measurement pins that. It stops waiting if the island
is removed or the LiveView disconnects, since the server has replied.

Costs: an event whose reply changed nothing also waits for the lock, and continuous typing in the form delays
the promise until the last change is acknowledged.

A server push is not delayed. Under a lock it still arrives before the props, so it can name a row that the
island does not have yet. A push that arrives with the patch that first adds its island, under a lock, finds no
island and is lost.

With the island's own event, measured the same way: without a lock `event, props, push, reply`; under one
`event, push, props, unlock, reply`.

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 5.6 | An event's promise waits for a lock | The decision above |
| 1.7, 6 | A push or reply payload with a key that its shape does not name, or a struct where a shape is declared, raises `EncodeError` and sends nothing. The design sends the declared fields only | The brief asks for it. A prop still sends the declared fields only |
| 1.7 | A struct inside a payload that has the pattern's keys raises `EncodeError`; a wrong type, a missing key, or a struct without the keys is refused by the guard with `FunctionClauseError` | The design's guards, with no catch-all clause, so the type checker keeps warning |
| 2.2 | The clauses are evaluated with `Code.eval_quoted/3` | `Module.eval_quoted` is deprecated in Elixir 1.20 |
| 3.1 | `event` and `push` names must differ within an island (`GZ109`); event names are lowercase, push names are any atom | A push name is never part of an attribute name |
| 3.2 | A JS command inside a shape or list is refused at compile time, and so are forms, streams, uploads and JS commands in a payload or reply (`GZ102`). A payload or reply that is not a map is `GZ111` | A command becomes a function, which only a whole prop can be |
| 3.2 | An optional event that is not wired leaves no prop, and is typed `on_x?:`. The "always `null`" rule holds for data props | `props.on_x?.(payload)` reads well, and there is no value to keep stable |
| 3.4 | `useServerEvent<Pushes>(name, fn)` types the payload as the union of the island's pushes. A second type argument, the name, narrows it | TypeScript cannot take one type argument and infer the other. A union of argument tuples gave the handler an implicit `any` |
| 3.4 | `useLive().js()` is a function, and throws `GZ414` before LiveView has mounted the island | The commands come from the hook |
| 3.4 | `useLive().pushEventTo` resolves with one reply or rejects, as `props.on_*` does | Section 5.6's rule, in both places |
| 3.4 | `Link` is written with `dynamic()`, without JSX | The package is compiled by `tsc` alone |
| 5.6 | A call before the join waits at most 30 s, LiveView's push timeout, then rejects | A server that never answers would leave a promise, and an optimistic row, for ever |
| 5.6 | "Inside a LiveView" is LiveView's own rule, `closest("[data-phx-session], [data-phx-teleported]")` | It has no public form |
| 5.6 | Every client message now names an island as `<.cart id="cart">`; earlier ones dropped the dot | The design's text for 5.6, and `EncodeError`, write it so |
| 1.2 | The README's optimistic store is made from a copy, `createOptimisticStore(() => [...props.todos], [])` | Generated props are read-only arrays, so the design's `() => props.items` does not type-check when written to |
| 9.6 | `assert_push/3` is a macro: atom keys and atoms in the pattern match the payload's strings, and variables bind | `assert_push cart, :highlight, %{id: "a1"}` as the design writes it |
| 9.6 | `emit/3` sends what a browser would: string keys, atoms as strings, dates and decimals as strings written by the test | A test cannot send what a component never could |

## Where the design was wrong or underspecified

- **Read-only props and optimistic stores (1.2, 1.5).** Above.
- **Pages without a LiveView (5.6, 7.1).** LiveView mounts hooks on them too. Phase 1's `connected()` was
  `true` there. It is now `false`, and JS commands work on such a page while events are refused.
- **A patch link in flight (5.6).** LiveView holds a diff back while a `patch` link is pending, and resolves the
  reply anyway. The runtime does not see that: the promise can then resolve before the props. Read in source,
  not run.
- **`push_event` and the DOM (5.6).** A push overtakes a locked patch, also one that adds the island it is for.
- **Types of LiveView's hook (3.4).** `phoenix_live_view`'s declarations do not resolve under `nodenext`
  resolution. `Commands`, the type of `js()`, is `any` there and LiveView's type under a bundler's resolution.

## Mistakes the type checker does not catch

At compile time nothing is said about these. Most are listed in `test/gizzard/events_test.exs`, which asserts
the first three:

| Mistake | What happens |
|---|---|
| An extra key in a payload or a reply | `EncodeError` when it runs |
| A payload whose type the checker does not know (`socket.assigns.count`, event params) | `FunctionClauseError` when it runs |
| A push to a DOM id that no island has | Nothing receives it, and nothing says so |
| A wrong value inside a list or a `{Module, fields}` struct | `EncodeError` when it runs |
| `{:noreply, socket}` from the handler of an event with `reply:` | The promise resolves with `null`, and TypeScript says it is the reply |
| `on_<name>` naming an event that no `handle_event/3` takes | The LiveView crashes, and the promise rejects |
| A missing `on_<name>` behind `{@props}` | The prop is absent, and calling it throws a `TypeError` |
| `{:reply, map, socket}` in place of `reply_<island>` | Sent unchecked (design 6.3) |

A `FunctionClauseError` from a generated clause prints its arguments in the crash log, as any function's does.
The payload of a push or a reply can hold what was meant to stay on the server.

## Lint exceptions

None new. Phase 1's one line in `assets/registry.ts` stays, and no rule changed.

## Private or fragile dependencies added

| Dependency | Guard |
|---|---|
| The loading classes are on the locked element until its changes are shown | `order.spec.ts` |
| `data-phx-session` and `data-phx-teleported`, to tell whether an island is in a LiveView | `events.spec.ts`, the root layout and dead page cases |
| `data-phx-link` and `data-phx-link-state`, which `Link` writes | `navigation.spec.ts` |

## Not covered by a test

- LiveView's push timeout of 30 s. The join timeout is tested with a fake clock, and the other ways to get no
  reply (disconnect, crash) are tested.
- A lock from `phx-submit`, `phx-click` or a hook on a surrounding element. Only `phx-change` is run.
- Nested and sticky LiveViews, and islands in a `<.portal>`, for events, pushes and locks.
- `phx-target` as a CSS selector on the call. A LiveComponent's `@myself` is run, and selectors through
  `useLive().pushEventTo`.
- A JS command prop run before the join, and `useLive().js()` before the mount.
- `useLive().pushEvent` inside a locked form.
- The development build, except for `GZ407`.
- Safari itself and mobile browsers. The WebKit run uses Playwright's build.

## Open risks for phase 4

- **Portals.** An island inside a teleported node is in a LiveView by `data-phx-teleported`, and its walk for a
  loading class goes up to the document, not to its view's root. Run events from a slot and from a portal.
- **Pushes and the DOM.** Streams change the DOM by their own observer. A push can name a stream row that has
  not arrived.
- **Slots and locks.** A slot ignores a lock that props wait for (design 5.7), so an event's promise can resolve
  after a slot has changed and before the props have.
- **The stale-island check** covers events, pushes and replies through the digest. Phase 4's slots must join it.
- **A file left behind.** As phase 2 noted, deleting the last island leaves its `gizzard.gen.ts`.
