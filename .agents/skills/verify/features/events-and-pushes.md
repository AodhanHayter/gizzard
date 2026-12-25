# An island talks to its LiveView

An island calls `props.on_<name>` and gets a reply, the server pushes to one island by its id, a JS command prop runs, and optimistic changes are kept or undone by what the server does.

## Sub-features

- `event-reply` sends an event, gets its typed reply and shows the server's change.
- `event-target` sends an event of an island in a LiveComponent to the component, with `phx-target={@myself}`.
- `push-one` reaches only the island that `push_<island>` names.
- `js-command` runs a `Phoenix.LiveView.JS` prop.
- `optimistic` shows a change at once, and keeps it or takes it back.
- `event-refused` refuses an event from an island outside a LiveView, with `GZ410`.
- `event-helpers` are `Gizzard.Test.emit/3` and `assert_push/3`.

## How to get to it (user POV)

- Open `/panels`: `Panel` islands `#a`, `#b` and `#inner` (inside a LiveComponent), each with `more`, `toggle`, `ping` and other buttons; the page has `push a`, `push b` and `crash`.
- Open `/todos`: a `Todos` island written as the README shows. The server takes 300 ms, refuses a todo titled `reject` and refuses to remove `Rent`. `/todos?form=1` puts it inside a `phx-change` form.
- Open `/rooted`: a `Panel` island `#root` in the root layout, outside the LiveView.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Reply and target.** Run `node .agents/skills/verify/scripts/drive.mjs /panels --name event-reply --click '#a .more' --expect '#a .said=replied 2' --expect '#a .qty=2' --click '#inner .more' --expect '#inner .qty=2' --expect '#got=' --expect '#b .qty=1'`. `#got` stays empty, so the LiveView did not get the component's event.
- **Push to one.** Run `node .agents/skills/verify/scripts/drive.mjs /panels --name push-one --click '#push-a' --expect '#a .notes=for a' --click '#push-b' --expect '#b .notes=for b' --expect '#a .notes=for a' --expect '#inner .notes='`.
- **JS command.** Run `node .agents/skills/verify/scripts/drive.mjs /panels --name js-command --click '#a .toggle' --expect '#flag.flagged=flag' --click '#push-a' --expect '#flag.flagged=flag'`. The class is added by the command, and a later patch keeps it.
- **Optimistic, kept and refused.** Run `node .agents/skills/verify/scripts/drive.mjs /todos --name optimistic --fill '#todos input=Tea' --click '#todos .add' --expect '#server=Milk,Rent,Tea' --expect '#todos li:nth-child(3) span=Tea' --click '#todos li:nth-child(2) button' --expect '#todos li:nth-child(2) span=Rent' --expect '#server=Milk,Rent,Tea'`. The added row is confirmed, and the refused removal brings `Rent` back.
- **Optimistic, offline.** Run `node .agents/skills/verify/scripts/drive.mjs /todos --name optimistic-offline --disconnect --click '#todos li:nth-child(1) button' --expect '#todos p=Not saved. Try again.' --expect '#todos li:nth-child(1) span=Milk' --connect`.
- **Outside a LiveView.** Run `node .agents/skills/verify/scripts/drive.mjs /rooted --name event-refused --click '#root .more' --expect '#root .said=Error: gizzard GZ410: <.panel id="root"> is not inside a LiveView, so "set_a" cannot be pushed. Render it from a LiveView, or from a sticky one in the layout.'`.
- **Test helpers.** After `stop.sh`, run `MIX_ENV=test devenv shell -- mix test test/gizzard/test_events_test.exs`. Every test passes.

## Gotchas

- `drive.mjs` splits `--expect` at the first `=`, so its selector cannot hold one: `#todos p`, not `[role=alert]`.
- `drive.mjs` sees the state after a step, not every state between. That a row appears before the server answers, and that no old value flickers back, is proven by `test/browser/optimistic.spec.ts`, which watches the DOM. The order of a reply, a push and the props, with and without a lock, is proven by `test/browser/order.spec.ts`. Run the suite for those claims.
- `--click` waits for `phx-click` acknowledgements only. After a click in an island, assert with `--expect`, which waits.
- An event is refused at once when the socket is down, and after 30 seconds when a LiveView never joins.
