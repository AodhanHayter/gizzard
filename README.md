# Gizzard

Gizzard is an Elixir library that puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the
changes, and Solid updates only the parts of the DOM that changed.

> **Pre-release. Do not use it in an application.** Islands can be declared, encoded, type-checked and tested.
> There are no events, streams, slots, forms, production server rendering, installer or Hex package yet.

## Declare an island

The declaration in Elixir is the source of truth. `use Gizzard` widens `attr` to the types of a browser, and
`solid` turns the attributes into a function component:

```elixir
defmodule MyAppWeb.Islands do
  use Gizzard

  @doc "A tally. Renders assets/solid/Tally.tsx."
  attr :label, :string, required: true
  attr :count, :integer, required: true
  solid :tally
end
```

Use it like any function component. LiveView warns at compile time about a misspelt, missing or mistyped
attribute:

```elixir
defmodule MyAppWeb.TallyLive do
  use Phoenix.LiveView
  import MyAppWeb.Islands

  def mount(_params, _session, socket), do: {:ok, assign(socket, count: 0)}

  def handle_event("add", _params, socket), do: {:noreply, update(socket, :count, &(&1 + 1))}

  def render(assigns) do
    ~H"""
    <button phx-click="add">Add one</button>
    <.tally label="Clicks" count={@count} />
    """
  end
end
```

Write the component against the generated types. `tsc` fails, naming the prop, if it disagrees with the
declaration:

```tsx
// assets/solid/Tally.tsx
import type { TallyProps } from "./gizzard.gen";

export default function Tally(props: TallyProps) {
  return (
    <p>
      {props.label}: {props.count}
    </p>
  );
}
```

A struct is sent only as the fields a type names, so that nothing else leaves the server. An Ash resource
may also be used bare, and sends its public attributes:

```elixir
attr :items, {:list, {MyApp.Shop.LineItem, [:id, :name, product: [:title]]}}, required: true
attr :user, MyApp.Accounts.User, required: true
```

[`Gizzard.Type`](lib/gizzard/type.ex) lists every type.

## Set it up

There is no installer yet. By hand, in the Mix project:

```elixir
# mix.exs
def project do
  [compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard], ...]
end

# config/dev.exs, so that a change of a declaration rewrites gizzard.gen.ts while the server runs
config :my_app, MyAppWeb.Endpoint,
  reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard]

# .formatter.exs
[import_deps: [:gizzard, ...]]
```

In the assets, add the `gizzard()` plugin of `gizzard/vite`, and in `app.js`:

```js
import { hooks as islands, ready } from "../solid/gizzard.gen";

const liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: { ...islands },
});
await ready; // server-rendered islands hydrate first; it never rejects
liveSocket.connect();
```

In a Dockerfile, copy the assets before `mix compile`, which reads them. The file that
`mix phx.gen.release --docker` writes copies them after, and then every island warns that its component does not
exist:

```dockerfile
COPY lib lib
COPY assets assets
RUN mix compile
```

An island that you declare in `test/support/` needs its own `test/support/assets/solid/` directory for its
component and its `gizzard.gen.ts`, because no other environment compiles it.

## Work with it

| Command | What it does |
|---|---|
| `mix gizzard.types` | Writes `assets/solid/gizzard.gen.ts` |
| `mix gizzard.types --check` | Fails, with the difference, if that file is stale. For CI |
| `mix gizzard.list [--json]` | Lists every island with its component and props |

In a test, `Gizzard.Test` reads what an island receives, without a browser:

```elixir
import Gizzard.Test

{:ok, view, _html} = live(conn, ~p"/tally")
assert %{"count" => 0} = props(island(view, "tally"))
```

Every error and warning has a code, listed in [docs/codes.md](docs/codes.md).

The design is in [docs/design/core.md](docs/design/core.md). What the code does differently, what no test
covers and what is still at risk are in the notes of [phase 1](docs/design/phase-1-notes.md) and
[phase 2](docs/design/phase-2-notes.md).

## Run all the tests

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`, which it does
not supply. Port 4747 must be free.

```sh
devenv shell -- mix test.all
```

From a clean checkout, that command:

1. fetches the Elixir dependencies;
2. installs the npm packages, which some Elixir tests use to type-check generated files;
3. runs the Elixir tests;
4. installs the Chromium, Firefox and WebKit builds that Playwright drives;
5. compiles the JavaScript package to `priv/static/`, runs `npm run lint` (oxlint, which also type-checks) and
   `npm run fmt:check` (oxfmt), builds the test application and runs the browser suite against it in the three
   browsers.

## Run one part

| Command (inside `devenv shell`) | What it does |
|---|---|
| `mix test` | The Elixir tests. Run `npm ci` first |
| `mix test.browser` | Steps 2, 4 and 5 |
| `npm run lint` | Lint and type-check every TypeScript file |
| `npm run fmt` | Format every TypeScript and JavaScript file |
| `npx playwright test hydrate` | One browser spec. Run `npm run build` and `npm run build:test-app` first |

The property test in `test/browser/probe.spec.ts` picks a new seed on each run. A failure prints it. To run the
same sequence again, set `GIZZARD_SEED` to that number.
