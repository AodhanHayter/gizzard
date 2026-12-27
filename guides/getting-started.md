# Getting started

Gizzard puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside Phoenix LiveView pages. The
server owns the data, LiveView sends the changes, and Solid updates only the parts of the DOM that changed.

You need Elixir 1.20, Phoenix LiveView 1.2.18 and Node 24, or later: see [Versions](#versions). The Elixir and
TypeScript code on these pages is taken from the example application in `examples/demo` of Gizzard's repository, and
is compiled and tested there. The shell commands and the Dockerfile come from it too, and the test suite does not run
them.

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
only where it finds the text that they go beside. Where it does not, it adds nothing to that file and prints the
lines and where they go. Then it says that Gizzard is not installed completely, and how many steps are left for you.
Running it again on an application that is complete changes nothing.

What it does with the assets depends on what builds them:

| Your assets | What the installer does |
|---|---|
| As `mix phx.new` of Phoenix 1.8 writes them | Moves them to Vite with `phoenix_vite` |
| As Phoenix 1.7 wrote them, with Tailwind 4 | The same, and prints the tags for your root layout |
| Vite, with its configuration and `package.json` in `assets/` | Keeps your setup and adds to it, whether `phoenix_vite` or you wrote it |
| Vite or a `package.json` in the project's root, Tailwind 3, Bun, more entries or arguments for esbuild, a watcher or an `assets.*` step of your own | Stops with `GZ703` and says what it found. It changes no file then, but `mix igniter.install` has already added `gizzard` and `phoenix_vite` to `mix.exs` and `mix.lock` |

In the last case move the build to Vite in `assets/` first and run the installer again, or
[set Gizzard up by hand](#set-it-up-by-hand). To take the two packages out again instead, run
`mix igniter.remove gizzard phoenix_vite`, without a package that you had already. `mix igniter.install` exits with 0
in this case too, so a script must run `mix gizzard.doctor` after it, which exits with 1 while the setup is incomplete.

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

## Set it up by hand

These are the steps of the installer, for an application that it refuses or a file that it leaves alone. Your
assets must be built by Vite 8 with `assets/` as its root, since the plugin reads `solid/gizzard.gen.ts` there and
writes the server bundle to `../priv/ssr`. The root layout must load the entry file with `type="module"`.

1. Add `{:gizzard, "~> 0.1.0-alpha.1"}` to `deps` in `mix.exs`, and Gizzard's compiler to `compilers:`:

<!-- code: examples/demo/mix.exs#compilers -->
```elixir
compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard],
```
<!-- /code -->

2. Let the endpoint in `config/dev.exs` run it when it reloads code:

<!-- code: examples/demo/config/dev.exs#reloadable_compilers -->
```elixir
reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard]
```
<!-- /code -->

3. Add `import_deps: [:gizzard]` to `.formatter.exs`, and `/priv/ssr/` to `.gitignore`.

4. Write a module with `use Gizzard` and an island, and its component, as in
   [your first island](#your-first-island). Import the module in `html_helpers/0` of your web module:

<!-- code: examples/demo/lib/demo_web.ex#import -->
```elixir
# The islands, as function components.
import DemoWeb.Islands
```
<!-- /code -->

5. Add the packages to `assets/package.json`. For a package from Hex, `gizzard` is `file:../deps/gizzard`. The
   example application, which lives in Gizzard's repository, names another path:

<!-- code: examples/demo/assets/package.json -->
```json
{
  "dependencies": {
    "@solidjs/web": "^2.0.6",
    "gizzard": "file:../../..",
    "phoenix": "file:../deps/phoenix",
    "phoenix_html": "file:../deps/phoenix_html",
    "phoenix_live_view": "file:../deps/phoenix_live_view",
    "solid-js": "^2.0.6",
    "topbar": "^3.0.0"
  },
  "devDependencies": {
    "@solidjs/vite-plugin": "^3.0.1",
    "@tailwindcss/vite": "^4.1.0",
    "daisyui": "^5.0.0",
    "phoenix_vite": "file:../deps/phoenix_vite",
    "tailwindcss": "^4.1.0",
    "typescript": "^7.1.2",
    "vite": "^8.4.6"
  }
}
```
<!-- /code -->

6. Let TypeScript check the components, in `assets/tsconfig.json`:

<!-- code: examples/demo/assets/tsconfig.json -->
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

7. In the Vite configuration add the imports, and `gizzard(solid)` to `plugins`:

<!-- code: examples/demo/assets/vite.config.mjs#vite_imports -->
```js
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
```
<!-- /code -->

8. Give the hooks to the `LiveSocket` and wait for `ready`, as in
   [what the installer connects](#what-the-installer-connects).

9. If `app.css` imports Tailwind with `source(none)`, tell it of the components:

<!-- code: examples/demo/assets/css/app.css#source -->
```css
@source "../solid";
```
<!-- /code -->

10. Install the packages, write the generated types and let the doctor check the result:

<!-- code: examples/demo/commands.sh#by_hand -->
```sh
mix deps.get
npm --prefix assets install
mix gizzard.types
mix gizzard.doctor
```
<!-- /code -->

For server rendering, see [its guide](server-rendering.md).

## Next

[Declaring islands](declaring-islands.md), [events and pushes](events-and-pushes.md) and
[testing](testing.md). `mix gizzard.gen.island` writes a declaration and its component for you.
