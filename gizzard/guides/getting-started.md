# Getting started

Gizzard puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside Phoenix LiveView pages. The
server owns the data, LiveView sends the changes, and Solid updates only the parts of the DOM that changed.

You need Elixir 1.20, Phoenix LiveView 1.2.18 and Node 24, or later: see [Versions](#versions). The Elixir and
TypeScript code on these pages is taken from the example application in `examples/demo` of Gizzard's repository, and
is compiled and tested there. The shell commands and the Dockerfile come from it too, and the test suite does not run
them.

To see larger islands before you install anything, clone the repository and
[run the demos](https://github.com/AodhanHayter/gizzard#try-the-demos).

## Versions

Gizzard's tests run with the newest of each of these and with the oldest:

| | From | Below | Needed |
|---|---|---|---|
| Elixir | 1.20 | 2.0 | Always |
| Phoenix | 1.7.21 | 2.0 | Always |
| Phoenix LiveView | 1.2.18 | 2.0 | Always |
| `phoenix_html` | 3.3 | 5.0 | Always. AshPhoenix and the files of `mix phx.new` need 4 |
| `solid-js`, `@solidjs/web` | 2.0.0 | 3.0 | Always |
| `@solidjs/vite-plugin` | 3.0.0 | 4.0 | Always |
| Vite | 8.0 | 9.0 | Always |
| Node | 24 | | To build, and to render on the server |
| `lazy_html` | 0.1.13 | 0.2 | To render on the server, and for `Gizzard.Test` |
| Ecto | 3.12 | 4.0 | If you use it |
| Ash | 3.33.10 | 4.0 | If you use it. It asks for Ecto 3.14 itself |
| AshPhoenix | 2.3.27 | 3.0 | If you use it |
| Igniter | 0.6.18 | 1.0 | For the installer |

If your `mix.lock` has an older version, Mix says that the lock is incompatible with `gizzard`. Update that package
first, such as with `mix deps.update phoenix_live_view`, and install then.

These are the oldest versions that Gizzard works with. Some of them have security
advisories that concern an application with or without Gizzard: `mix hex.audit` lists those of yours.

## Install

In a new or existing Phoenix application, run the installer. `--ssr` renders islands on the server as well, and a
release then needs Node at run time.

<!-- code: ../examples/demo/commands.sh#install -->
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
only where it finds the text that they go beside. Where it does not, it adds nothing to that file and prints the
lines and where they go. Then it says that Gizzard is not installed completely, and how many steps are left for you.
Running it again on an application that is complete changes nothing.

What it does with the assets depends on what builds them:

| Your assets | What the installer does |
|---|---|
| As `mix phx.new` of Phoenix 1.8 writes them | Moves them to Vite with `phoenix_vite` |
| As Phoenix 1.7 wrote them, with Tailwind 4 | The same, and prints the tags for your root layout |
| Vite, with its configuration and `package.json` in `assets/` | Keeps your setup and adds to it, whether `phoenix_vite` or you wrote it |
| Vite or a `package.json` in the project's root, Tailwind 3, Bun, more entries or arguments for esbuild, a watcher or an `assets.*` step of your own | Stops with `GZ703` and exit status 1, says what it found and changes no file. `mix igniter.install` may have added `gizzard` and `phoenix_vite` to `mix.exs` and `mix.lock` before |

In an [umbrella](#umbrellas) the installer needs one more step.

With another asset build move it to Vite in `assets/` first and run the installer again, or
[set Gizzard up by hand](#set-it-up-by-hand). To undo what was added instead, remove `gizzard` and `phoenix_vite`
from `deps` in `mix.exs` and run `mix deps.unlock --unused`. Or restore both files from version control, if you had
committed them.

Vite's build empties `priv/static/` and fills it from `assets/public/`, so the installer moves your files there. It stops
with `GZ703` and names the files if it cannot: dotfiles such as `.well-known/`, your own files in
`priv/static/assets/`, files that git ignores, such as uploads, links, what `mix phx.digest` wrote, and anything in
`priv/ssr/`, where the server bundle goes. Do what the message says and run it again. Afterwards put static files in
`assets/public/`, and let your application write uploads to a directory outside `priv/static/`: each build deletes what
else is there.

Then start the server and open `/gizzard`:

<!-- code: ../examples/demo/commands.sh#run -->
```sh
mix phx.server
```
<!-- /code -->

If something does not work, ask the doctor. It says which part of the setup is wrong and how to fix it, and exits with
status 1 then. A script should run it after the install, since `mix igniter.install` exits with 0 when another package
stops it:

<!-- code: ../examples/demo/commands.sh#doctor -->
```sh
mix gizzard.doctor
mix gizzard.doctor --format json
```
<!-- /code -->

## Your first island

An island is declared in Elixir, as a function component with `attr` and `slot`, and `solid` names its component:

<!-- code: ../examples/demo/lib/demo_web/islands.ex#hello -->
```elixir
@doc "A greeting with a button. Renders assets/solid/Hello.tsx."
attr :name, :string, required: true
solid :hello
```
<!-- /code -->

The component is a Solid component in `assets/solid/`, typed by what `mix compile` generates from the declaration:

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

Use it in HEEx like any component: `<.hello name={@name} />`. LiveView warns at compile time about a misspelt or
missing attribute, and `tsc` fails if the component disagrees with the declaration.

## What the installer connects

Your entry file imports the generated hooks and waits for the islands that the server rendered:

<!-- code: ../examples/demo/assets/js/app.js#hooks_import -->
```js
import { LiveSocket } from "phoenix_live_view";
import { hooks as islands, ready } from "../solid/gizzard.gen";
```
<!-- /code -->

<!-- code: ../examples/demo/assets/js/app.js#connect -->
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

<!-- code: ../examples/demo/assets/vite.config.mjs#vite_plugin -->
```js
gizzard(solid),
```
<!-- /code -->

## Umbrellas

Install Gizzard in the web application of the umbrella, and not in its root. The installer needs the umbrella's
`config/` there for a moment, so link it, and remove the link afterwards:

<!-- code: ../examples/demo/commands.sh#umbrella -->
```sh
cd apps/my_app_web
ln -s ../../config config
mix igniter.install gizzard --ssr
rm config
```
<!-- /code -->

Without the link the installer stops with `GZ704`, and may leave `gizzard` and `phoenix_vite` in the `mix.exs`.

Then work as in any application:

- **In the root:** `mix phx.server`, `mix compile`, `mix test` and `mix gizzard.types`.
- **In the web application:** `mix gizzard.doctor` and `mix gizzard.gen.island`.

Islands belong to the application whose `assets/` has their components, so declare them in the web application. For a
release, build its assets as [the deployment guide](deployment.md) says, with `MIX_BUILD_PATH` set to the `_build/prod`
of the umbrella's root. To set Gizzard up [by hand](#set-it-up-by-hand) in an umbrella, change `config/` in the root and
everything else in the web application, and write the paths to `deps/` and `_build/` from there, such as
`file:../../../deps/gizzard`.

## Set it up by hand

These are the steps of the installer, for an application that it refuses or a file that it leaves alone. The code is
that of the example application. Write the names of your application in place of `Demo`, `DemoWeb` and `:demo`.

Your assets must be built by Vite 8 with `assets/` as its root, since the plugin reads `solid/gizzard.gen.ts` there and
writes the server bundle to `../priv/ssr`. The root layout must load the entry file with `type="module"`.

1. If Vite does not build your assets yet, move them to it. What to do depends on what wrote them:

   - **Phoenix 1.8:** run the commands below.
   - **Phoenix 1.7, with Tailwind 4:** run the commands. They leave the root layout as it is, so the pages have no
     JavaScript until you put the tags below in place of its script and stylesheet tags.
   - **Phoenix 1.7, with Tailwind 3:** upgrade to Tailwind 4 first, since the commands install that version. In `app.css`
     write `@import "tailwindcss";` and `@config "../tailwind.config.js";` in place of the three lines that load Tailwind,
     so that it still reads your configuration. Tailwind 4 also renamed classes and changed defaults. Change yours as
     [its upgrade guide](https://tailwindcss.com/docs/upgrade-guide) says, which can be much work and which this page does
     not cover. Then go on as with Tailwind 4, and look at your pages at the end.
   - **Anything else:** move the build to Vite yourself.

   **Before you run the commands,** look at `priv/static/`. The commands move its files to `assets/public/`, and the first
   build then deletes what is left there:

   - If there is a `cache_manifest.json`, run `mix phx.digest.clean --all`. The commands would move the digested copies
     too, and browsers would get old ones. First move a `.gz` of your own that lies beside a file of the same name, such
     as `data.csv.gz` beside `data.csv`, to `assets/public/`: the command deletes it as well.
   - Move uploads, and what else your application writes itself, to a directory outside `priv/static/`, and let the
     application write them there. In `assets/public/` git may no longer ignore them, and each build copies them.
   - Move dotfiles such as `.well-known/assetlinks.json` to the same path under `assets/public/`. The commands pass over
     them.
   - Move your own files in `priv/static/assets/` to another directory in `assets/public/`, such as `fonts/`, name it in
     `static_paths/0` and change their links. The commands pass over them too, and let browsers keep what is under
     `/assets/` for a year.
   - Replace links by what they lead to, or the commands take the files out of the directory behind them.
   - Move your own files out of `priv/ssr/`, which is for the server bundle.
   - Remove a `static_url` from `config/dev.exs`. The commands replace it.

   The commands write `assets/package.json` and `assets/vite.config.mjs`. They ask for Vite 6, which step 3 raises to 8.

<!-- code: ../examples/demo/commands.sh#vite -->
```sh
mix archive.install hex igniter_new
mix igniter.install phoenix_vite
```
<!-- /code -->

   The tags for a layout of Phoenix 1.7:

<!-- code: test/support/layout_tags.html.heex -->
```heex
<PhoenixVite.Components.assets
  names={["js/app.js", "css/app.css"]}
  manifest={{:demo, "priv/static/.vite/manifest.json"}}
  dev_server={PhoenixVite.Components.has_vite_watcher?(DemoWeb.Endpoint)}
  to_url={fn p -> static_url(@conn, p) end}
/>
```
<!-- /code -->

   In the templates of Phoenix 1.7, also write the path of an image as `static_url(DemoWeb.Endpoint, ~p"/images/logo.svg")`.
   In development only Vite serves the files of `assets/public/`.

   If `app.css` or `tailwind.config.js` names a plugin from npm, add its package to `assets/package.json`. Phoenix 1.7
   names `@tailwindcss/forms`, which was built into the Tailwind program that it ran:

<!-- code: ../examples/demo/commands.sh#tailwind_forms -->
```sh
(cd assets && npm install --save-dev @tailwindcss/forms)
```
<!-- /code -->

2. Add `{:gizzard, "~> 0.1.0-alpha.4"}` to `deps` in `mix.exs`, unless the installer has done it. Add Gizzard's compiler
   to `compilers:` in `project/0`. Phoenix 1.7 did not write that line, so add the whole of it:

<!-- code: ../examples/demo/mix.exs#compilers -->
```elixir
compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard],
```
<!-- /code -->

3. Fetch Gizzard, and add the npm packages to `assets/package.json`. Gizzard's own comes from `deps/`. If your
   application has TypeScript already, leave out `typescript@7`. If your package manager is not npm, add the same
   packages with yours, and `gizzard` as `file:../deps/gizzard`:

<!-- code: ../examples/demo/commands.sh#by_hand_packages -->
```sh
mix deps.get
(cd assets && npm install --save-dev vite@8 @solidjs/vite-plugin@3 typescript@7)
(cd assets && npm install ../deps/gizzard solid-js@2 @solidjs/web@2)
```
<!-- /code -->

4. Let the endpoint in `config/dev.exs` run the compiler when it reloads code:

<!-- code: ../examples/demo/config/dev.exs#reloadable_compilers -->
```elixir
reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard]
```
<!-- /code -->

5. Let your application translate the errors of a form, in `config/config.exs`:

<!-- code: ../examples/demo/config/config.exs#translate_error -->
```elixir
config :gizzard, translate_error: {DemoWeb.CoreComponents, :translate_error}
```
<!-- /code -->

6. If the root layout has `PhoenixVite.Components.assets`, as `phoenix_vite` writes it, add a watcher to the endpoint in
   `config/test.exs`. Without it, `mix test` fails until the assets are built:

<!-- code: ../examples/demo/config/test.exs#test_assets -->
```elixir
# The layout links the development server's files, so a test run needs no built assets. The server is off, so
# the watcher does not run.
watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}]
```
<!-- /code -->

7. Add `:gizzard` to `import_deps:` in `.formatter.exs`, and `/priv/ssr/` to `.gitignore`.

8. Write the component `assets/solid/Hello.tsx`, as in [your first island](#your-first-island), and the module that
   declares it, `lib/demo_web/islands.ex`:

<!-- code: ../examples/demo/lib/demo_web/islands.ex#module -->
```elixir
defmodule DemoWeb.Islands do
  @moduledoc "The islands of this application: SolidJS components in `assets/solid/`."
  use Gizzard

  @doc "A greeting with a button. Renders assets/solid/Hello.tsx."
  attr :name, :string, required: true
  solid :hello
end
```
<!-- /code -->

9. Import the module in `html_helpers/0` of your web module:

<!-- code: ../examples/demo/lib/demo_web.ex#import -->
```elixir
# The islands, as function components.
import DemoWeb.Islands
```
<!-- /code -->

10. Write a page that shows the island, `lib/demo_web/live/hello_live.ex`:

<!-- code: ../examples/demo/lib/demo_web/live/hello_live.ex -->
```elixir
defmodule DemoWeb.HelloLive do
  @moduledoc "A page with the example island of `mix gizzard.install`. Delete it when you have your own."
  use DemoWeb, :live_view

  def mount(_params, _session, socket), do: {:ok, assign(socket, name: "Gizzard")}

  def render(assigns) do
    ~H"""
    <.hello name={@name} />
    """
  end
end
```
<!-- /code -->

11. Give the page a route, in the scope of your router that has `pipe_through :browser`:

<!-- code: ../examples/demo/lib/demo_web/router.ex#hello_route -->
```elixir
live "/gizzard", HelloLive
```
<!-- /code -->

12. Let TypeScript check the components, in `assets/tsconfig.json`. If you have no such file, or the one that
    `mix phx.new` wrote, this is the whole of it. If the file is your own, keep it, and add the options that it lacks and
    `solid/**/*` in `include`. If its `jsxImportSource` or `jsx` is for another library, leave those as they are, and give
    `assets/solid/` a `tsconfig.json` of its own with these options and `"include": ["**/*"]`. If yours then reports errors in
    `solid/`, it follows the imports of `app.js`: add `js/app.js` to its `exclude`.

<!-- code: ../examples/demo/assets/tsconfig.json -->
```json
{
  "compilerOptions": {
    "allowJs": true,
    "noEmit": true,
    "target": "es2022",
    "jsx": "preserve",
    "jsxImportSource": "@solidjs/web",
    "skipLibCheck": true,
    "preserveSymlinks": true,
    "module": "preserve",
    "moduleResolution": "bundler"
  },
  "include": ["js/**/*", "solid/**/*"]
}
```
<!-- /code -->

13. In the Vite configuration add the imports, and `gizzard(solid)` to `plugins`:

<!-- code: ../examples/demo/assets/vite.config.mjs#vite_imports -->
```js
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
```
<!-- /code -->

14. In `assets/js/app.js` import the hooks, give them to the `LiveSocket` and wait for `ready`, as in
    [what the installer connects](#what-the-installer-connects). Leave out `...colocatedHooks` if your file does not
    import it, as that of Phoenix 1.7 does not.

15. If `app.css` imports Tailwind with `source(none)`, tell it of the components:

<!-- code: ../examples/demo/assets/css/app.css#source -->
```css
@source "../solid";
```
<!-- /code -->

16. Write the generated types and let the doctor check the result:

<!-- code: ../examples/demo/commands.sh#by_hand -->
```sh
mix gizzard.types
mix gizzard.doctor
```
<!-- /code -->

Then start the server with `mix phx.server` and open `/gizzard`. For server rendering, see
[its guide](server-rendering.md).

## Next

[Declaring islands](declaring-islands.md), [events and pushes](events-and-pushes.md) and
[testing](testing.md). `mix gizzard.gen.island` writes a declaration and its component for you.
