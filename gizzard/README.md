# Gizzard

Gizzard is an Elixir library that puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the
changes, and Solid updates only the parts of the DOM that changed. Events are typed and checked at compile time, a
form stays a LiveView form, a stream stays a LiveView stream, and pages can be rendered on the server.

> **Alpha.** The API can change before 0.1.0.

## Install

It needs Elixir 1.20, LiveView 1.2.18, Phoenix 1.7.21 and Node 24, or later versions of them.
[Getting started](guides/getting-started.md#versions) has the versions of Ecto, Ash and the rest. In a Phoenix
application:

<!-- code: ../examples/demo/commands.sh#install -->
```sh
mix archive.install hex igniter_new
mix igniter.install gizzard --ssr
```
<!-- /code -->

Start the server, and open `/gizzard`. `mix gizzard.doctor` checks the setup.

## An island

Declare it in Elixir. The declaration is also the list of what may leave the server:

<!-- code: ../examples/demo/lib/demo_web/islands.ex#hello -->
```elixir
@doc "A greeting with a button. Renders assets/solid/Hello.tsx."
attr :name, :string, required: true
solid :hello
```
<!-- /code -->

Write it in Solid, typed by what `mix compile` generates:

<!-- code: ../examples/demo/assets/solid/Hello.tsx#component -->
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

And use it like any function component: `<.hello name={@name} />`.

[The demos](https://github.com/AodhanHayter/gizzard#try-the-demos) show larger islands: a seat map, a team board and a
monitor of the BEAM.

## Guides

- [Getting started](guides/getting-started.md)
- [Declaring islands](guides/declaring-islands.md) and their types
- [Events and pushes](guides/events-and-pushes.md)
- [Streams](guides/streams.md) and [slots](guides/slots.md)
- [Forms and uploads](guides/forms-and-uploads.md), with Ecto or [Ash](guides/ash.md)
- [UI SDK components](guides/ui-sdk.md): a select, a combobox and a dialog, from Solid and from HEEx.
  The package `gizzard_ui` copies them into an application
- [Server rendering](guides/server-rendering.md) and [deployment](guides/deployment.md), with a Dockerfile and a
  strict Content-Security-Policy
- [Testing](guides/testing.md) and [troubleshooting](guides/troubleshooting.md)
- [The diagnostic codes](docs/codes.md)

## For agents

`usage-rules.md`, with more in `usage-rules/`, says what an agent that knows React gets wrong in Solid 2, when not
to use an island, and the security rules. The [`usage_rules`](https://hexdocs.pm/usage_rules) package puts them in an
application's `AGENTS.md`. `mix gizzard.list --json` and `Gizzard.Info.islands/1` describe every island of an
application, so that an agent can find an island's props and file without reading the source.

## Commands

| Command | What it does |
|---|---|
| `mix gizzard.install` | Installs Gizzard, run by `mix igniter.install gizzard` |
| `mix gizzard.gen.island NAME [name:type ...]` | Declares an island and writes its component |
| `mix gizzard.doctor [--format json]` | Checks the setup, one fix for each failure |
| `mix gizzard.types [--check]` | Writes `assets/solid/gizzard.gen.ts`, or fails if it is stale |
| `mix gizzard.list [--json]` | Lists every island |

## Licence

MIT. See [LICENSE](LICENSE).
