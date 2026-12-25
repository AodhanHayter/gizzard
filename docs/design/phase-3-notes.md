# Phase 3 notes

Phase 3 added events from an island to the server with typed replies, pushes to one island, JS commands as
props, navigation links and the full `useLive()`.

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

Without a lock, one server message applies the props, then dispatches the server push, then resolves the
promise. Under a lock the props wait for the form's acknowledgement, and the push and the reply do not.

### Decision

**An event's promise resolves after the props of the same reply are in the island, also under a lock**, the
brief's choice (a). After the reply, the runtime looks for a `phx-*-loading` class on the elements around the
island and, while there is one, waits. It uses what LiveView documents in its guide "Syncing changes": an
element that pushed an event keeps a loading class until every event is acknowledged, and the changes to a form
are shown only then. The measurement pins the one thing the guide does not say: the changes are in the page
before the class is gone.

A server push is not delayed. Under a lock it still arrives before the props, so it can name a row that the
island does not have yet.
