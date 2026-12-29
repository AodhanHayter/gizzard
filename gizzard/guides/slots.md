# Slots

A `slot` is HEEx that LiveView renders and keeps patching inside the island. The default slot arrives as
`props.children`, and a named slot as `props.<name>`:

<!-- code: ../examples/demo/lib/demo_web/islands.ex#panel -->
```elixir
@doc "A panel that folds. Renders assets/solid/Panel.tsx."
attr :title, :string, required: true
slot :inner_block, required: true
slot :footer
solid :panel
```
<!-- /code -->

<!-- code: ../examples/demo/lib/demo_web/live/panel_live.ex#call -->
```elixir
<.panel title="Orders">
  <p>{@count} orders</p>
  <:footer>
    <button type="button" class="btn" phx-click="add">Add one</button>
  </:footer>
</.panel>
```
<!-- /code -->

The component places each slot where it likes:

<!-- code: ../examples/demo/assets/solid/Panel.tsx#component -->
```tsx
import { createSignal, Show } from "solid-js";

import type { PanelProps } from "./gizzard.gen";

export default function Panel(props: PanelProps) {
  const [open, setOpen] = createSignal(true);
  return (
    <section class="card border p-4">
      <button type="button" class="btn" onClick={() => setOpen((value) => !value)}>
        {props.title}
      </button>
      <Show when={open()}>
        {props.children}
        {props.footer}
      </Show>
    </section>
  );
}
```
<!-- /code -->

The place can be outside the island too, such as a dialog that Solid's `<Portal>` puts at the end of the page.
`phx-click`, `phx-hook`, forms, LiveComponents and other islands work inside a slot, and LiveView keeps their DOM
nodes while the component hides, shows or moves the slot's place.

## Rules

- **A slot is one element, and can be in one place.** Placing it twice logs `GZ416`.
- A slot takes no attributes. `solid` refuses a slot that declares them.
- **Do not write `:let` on a slot of an island.** The compiler cannot warn about it, and the component gives a slot
  no value: a variable is always `nil`, and a pattern raises when the page renders.
- A call with a body gives the default slot, also when the body holds only named slots, as for any component.
- **A hook in a slot that appears after the page has loaded runs `mounted()` before the content is in its place.**
  Measure layout in the hook's `updated()`, or a frame later.
- A slot does not wait for a locked form: it updates at once, while props wait for the acknowledgement.
- As in any LiveView input, the next patch resets the text of an input in a slot that does not have the focus.
- Slots need a browser that knows the CSS selector `:has()`: Chrome 105, Safari 15.4, Firefox 121 or later.

In a test, `slot_html/2` reads a slot, because `Phoenix.LiveViewTest` cannot see inside a portal. See
[testing](testing.md).
