# Getting started

Gizzard puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside Phoenix LiveView pages. The
server owns the data, LiveView sends the changes, and Solid updates only the parts of the DOM that changed.

You need Elixir 1.20, Phoenix LiveView 1.2 and Node 24. Every block of code on these pages is taken from the
example application in `examples/demo` of Gizzard's repository, which the test suite compiles, type-checks and
drives in a browser.

## Install

In a new or existing Phoenix application, run the installer. `--ssr` renders islands on the server as well, and a
release then needs Node at run time.

<!-- code: examples/demo/commands.sh#install -->
```sh
mix archive.install hex igniter_new
mix igniter.install gizzard --ssr
```
<!-- /code -->

The installer:

- moves the assets of `mix phx.new` to Vite, with `phoenix_vite`;
- adds `:gizzard` to `compilers:` and to the endpoint's `reloadable_compilers`;
- adds the island hooks to `assets/js/app.js`;
- writes one island, `<.hello>`, and a page at `/gizzard` that shows it.

It changes Elixir files through their syntax tree. In `app.js`, the Vite configuration and `app.css` it adds lines
only where it finds the text that they go beside. Where it does not, it changes nothing in that file and prints the
lines and where they go. Running it again changes nothing. An application that builds its assets with a script of
its own must move to Vite first.

Then start the server and open `/gizzard`:

<!-- code: examples/demo/commands.sh#run -->
```sh
mix phx.server
```
<!-- /code -->

If something does not work, ask the doctor. It says which part of the setup is wrong and how to fix it:

<!-- code: examples/demo/commands.sh#doctor -->
```sh
mix gizzard.doctor
mix gizzard.doctor --format json
```
<!-- /code -->

## Your first island

An island is declared in Elixir, as a function component with `attr` and `slot`, and `solid` names its component:

<!-- code: examples/demo/lib/demo_web/islands.ex#hello -->
```elixir
@doc "A greeting with a button. Renders assets/solid/Hello.tsx."
attr :name, :string, required: true
solid :hello
```
<!-- /code -->

The component is a Solid component in `assets/solid/`, typed by what `mix compile` generates from the declaration:

<!-- code: examples/demo/assets/solid/Hello.tsx#component -->
```tsx
import { createSignal } from "solid-js";

import type { HelloProps } from "./gizzard.gen";

export default function Hello(props: HelloProps) {
  const [clicks, setClicks] = createSignal(0);
  return (
    <section>
      <p>Hello, {props.name}!</p>
      <button type="button" onClick={() => setClicks((value) => value + 1)}>
        Clicked {clicks()} times
      </button>
    </section>
  );
}
```
<!-- /code -->

Use it in HEEx like any component: `<.hello name={@name} />`. LiveView warns at compile time about a misspelt or
missing attribute, and `tsc` fails if the component disagrees with the declaration.

## What the installer connects

Your entry file imports the generated hooks and waits for the islands that the server rendered:

<!-- code: examples/demo/assets/js/app.js#hooks_import -->
```js
import { LiveSocket } from "phoenix_live_view";
import { hooks as islands, ready } from "../solid/gizzard.gen";
```
<!-- /code -->

<!-- code: examples/demo/assets/js/app.js#connect -->
```js
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: { _csrf_token: csrfToken },
  hooks: { ...colocatedHooks, ...islands },
});

// Islands that the server rendered hydrate first. `ready` never rejects.
await ready;
liveSocket.connect();
```
<!-- /code -->

The Vite configuration takes the plugin, which you give Solid's:

<!-- code: examples/demo/assets/vite.config.mjs#vite_plugin -->
```js
gizzard(solid),
```
<!-- /code -->

## Next

[Declaring islands](declaring-islands.md), [events and pushes](events-and-pushes.md) and
[testing](testing.md). `mix gizzard.gen.island` writes a declaration and its component for you.
