# Gizzard

[SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the changes,
and Solid updates only the parts of the DOM that changed.

> **Alpha.** The API can change before 0.1.0.

**[Start with the library's README](gizzard/README.md)**, or with the
[documentation](https://hexdocs.pm/gizzard).

| Directory | What it is |
|---|---|
| [`gizzard/`](gizzard/README.md) | The library, on Hex as [`gizzard`](https://hex.pm/packages/gizzard), with its guides and tests |
| [`gizzard_ui/`](gizzard_ui/README.md) | `gizzard_ui`, which copies [UI SDK](https://ui-sdk.dev) components into an application |
| [`examples/demo/`](examples/demo) | An application that uses every feature. The guides take their code from it |
| [`examples/ui_sdk/`](examples/ui_sdk/README.md) | An application with UI SDK. `gizzard_ui` takes its components from it |

## Try the demos

The example application in `examples/demo` uses the main features. A seat map, a team board and a
monitor of the BEAM show large islands, each beside the same page in plain LiveView. To run it, clone the repository.
You need Elixir 1.20 and Node 24, or later, and ports 4000 and 5173 free:

<!-- code: ../examples/demo/commands.sh#try -->
```sh
git clone https://github.com/AodhanHayter/gizzard.git
cd gizzard
(cd gizzard && mix deps.get)
npm ci
npm run build
cd examples/demo
mix setup
mix phx.server
```
<!-- /code -->

Then open [localhost:4000](http://localhost:4000).

## Working on Gizzard

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`. Ports 4747, 4748
and 4749 must be free, and for the example 4760 and 5176. Run `npm ci` in the root, after `mix deps.get` in
`gizzard/`, and the `mix` commands in `gizzard/`, inside `devenv shell`:

| Command | What it does |
|---|---|
| `mix test.all` | Everything but the install tests: dependencies, the package build, the Elixir tests, the browser tests in Chromium, lint, format, and the example application |
| `mix test.install` | Installs Gizzard into generated applications and drives them. It needs the network, ports 4000, 4750, 5173 and 5200, and some minutes |
| `mix test.quick` | While working: the Elixir tests but the slow ones, and the browser tests. Run `mix test.all` once first, for the npm packages and the browser |
| `mix test` | The Elixir tests. Run `npm ci` in the root, and `npm run build` and `npm run build:test-app`, first |
| `mix test.browser` | The browser suite |
| `mix test.example` | The example application: compile, type-check, test and browser |
| `mix test.ui_sdk` | The example with UI SDK in `examples/ui_sdk`, and the package `gizzard_ui`, also in a generated application. It needs the network and ports 4000, 4770, 5173 and 5186. Not part of `mix test.all` |
| `mix guides` | Writes the code of the guides, the README and the usage rules from their sources |
| `mix docs` | The documentation |
| `npm run lint`, `npm run fmt` | In the root: lint with type-checking, and format, for the whole repository |

`GIZZARD_LIVE_VIEW=main devenv shell -- mix test.all` runs everything against LiveView's `main` branch, with
dependencies and builds of its own under `tmp/live_view_main/`.

`GIZZARD_DEPS=oldest devenv shell -- mix test.all` runs everything with the oldest version that each requirement
allows, and so does `GIZZARD_DEPS=oldest devenv shell -- mix test.install` for the installer. The versions are in one
table in `mix.exs`, and the dependencies and builds under `tmp/oldest/`. Only `node_modules/` is shared: it has the
oldest Solid and Vite until the run ends, so run `npm ci` in the root after a run that failed. Run `mix test.all` once without the
variable first, because lint reads the types of `deps/`.

A failed property test of `gizzard/test/browser/probe.spec.ts` prints its seed: set `GIZZARD_SEED` to it to run the same
sequence again.

[RELEASING.md](RELEASING.md) has the steps of a release of each package.

The design is in `gizzard/docs/design/core.md`, and the notes of each phase beside it say what differs from it and what no
test covers.

## Licence

MIT. See [LICENSE](LICENSE).
