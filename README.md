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

<!-- code: examples/demo/commands.sh#install -->
```sh
mix archive.install hex igniter_new
mix igniter.install gizzard --ssr
```
<!-- /code -->

Start the server, and open `/gizzard`. `mix gizzard.doctor` checks the setup.

## An island

Declare it in Elixir. The declaration is also the list of what may leave the server:

<!-- code: examples/demo/lib/demo_web/islands.ex#hello -->
```elixir
@doc "A greeting with a button. Renders assets/solid/Hello.tsx."
attr :name, :string, required: true
solid :hello
```
<!-- /code -->

Write it in Solid, typed by what `mix compile` generates:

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

And use it like any function component: `<.hello name={@name} />`.

## Try the demos

The example application in `examples/demo` uses the main features. A seat map, a team board and a
monitor of the BEAM show large islands, each beside the same page in plain LiveView. To run it, clone the repository.
You need Elixir 1.20 and Node 24, or later, and ports 4000 and 5173 free:

<!-- code: examples/demo/commands.sh#try -->
```sh
git clone https://github.com/AodhanHayter/gizzard.git
cd gizzard
mix deps.get
npm ci
npm run build
cd examples/demo
mix setup
mix phx.server
```
<!-- /code -->

Then open [localhost:4000](http://localhost:4000).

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

## Working on Gizzard

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`. Ports 4747, 4748
and 4749 must be free, and for the example 4760 and 5176. Run these inside `devenv shell`:

| Command | What it does |
|---|---|
| `mix test.all` | Everything but the install tests: dependencies, the package build, the Elixir tests, the browser tests in Chromium, Firefox and WebKit, lint, format, and the example application |
| `mix test.install` | Installs Gizzard into generated applications and drives them. It needs the network, ports 4000, 4750, 5173 and 5200, and some minutes |
| `mix test` | The Elixir tests. Run `npm ci`, `npm run build` and `npm run build:test-app` first |
| `mix test.browser` | The browser suite |
| `mix test.example` | The example application: compile, type-check, test and browser |
| `mix test.ui_sdk` | The example with UI SDK in `examples/ui_sdk`, and the package `gizzard_ui`, also in a generated application. It needs the network and ports 4000, 4770, 5173 and 5186. Not part of `mix test.all` |
| `mix guides` | Writes the code of the guides, the README and the usage rules from their sources |
| `mix docs` | The documentation |
| `npm run lint`, `npm run fmt` | Lint with type-checking, and format |

`GIZZARD_LIVE_VIEW=main devenv shell -- mix test.all` runs everything against LiveView's `main` branch, with
dependencies and builds of its own under `tmp/live_view_main/`.

`GIZZARD_DEPS=oldest devenv shell -- mix test.all` runs everything with the oldest version that each requirement
allows, and so does `GIZZARD_DEPS=oldest devenv shell -- mix test.install` for the installer. The versions are in one
table in `mix.exs`, and the dependencies and builds under `tmp/oldest/`. Only `node_modules/` is shared: it has the
oldest Solid and Vite until the run ends, so run `npm ci` after a run that failed. Run `mix test.all` once without the
variable first, because lint reads the types of `deps/`.

A failed property test of `test/browser/probe.spec.ts` prints its seed: set `GIZZARD_SEED` to it to run the same
sequence again.

The source is at [github.com/AodhanHayter/gizzard](https://github.com/AodhanHayter/gizzard). `RELEASING.md` has the
steps of a release.

The design is in `docs/design/core.md`, and the notes of each phase beside it say what differs from it and what no
test covers.

## Licence

MIT. See [LICENSE](LICENSE).
