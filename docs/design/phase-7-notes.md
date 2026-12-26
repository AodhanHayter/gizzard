# Phase 7 notes

Phase 7 makes installing Gizzard into a real Phoenix application work: the installer, the doctor, the generator, the
example application, the guides, the usage rules and a package that can be published. Nothing was published. The
licence is MIT.

This file records the baseline and its surprises, the container check, the defects found in the library, where the
code differs from [core.md](core.md), what the installer cannot do, what no test covers, what is left before a first
release and what of phase 8 is unbuilt.

## The baseline, by hand

A fresh `mix phx.new` application (`phx_new` 1.8.19, Phoenix 1.8.19, LiveView 1.2.18, Elixir 1.20.5, OTP 28,
Node 24) generates esbuild and Tailwind through their Hex packages, no `package.json`, a JavaScript `app.js` with
colocated hooks, and a `tsconfig.json` for editors. `phoenix_vite` 0.6.1 is still the practical route to Vite.
[`test/install/baseline_test.exs`](../../test/install/baseline_test.exs) repeats every step from scratch, and loads the
page in Chromium in development and from a `mix release`.

| # | Step | Where |
|---|---|---|
| 1 | Add `gizzard`, `phoenix_vite` and, for the installers, `igniter`. Remove `only: :test` from `lazy_html` | `mix.exs` |
| 2 | `mix phoenix_vite.install` | |
| 3 | `:gizzard` after `Mix.compilers()`, keeping `:phoenix_live_view` | `mix.exs` `compilers:` |
| 4 | `reloadable_compilers: [:phoenix_live_view, :gettext, :elixir, :app, :gizzard]` | `config/dev.exs`, endpoint |
| 5 | `config :gizzard, :translate_error` | `config/config.exs` |
| 6 | The SSR adapters, and `plug Gizzard.SSR` in the browser pipeline | `config/dev.exs`, `config/prod.exs`, router |
| 7 | `import_deps: [:gizzard]` | `.formatter.exs` |
| 8 | A declaration module, imported in `html_helpers`, a component and a page | `lib/`, `assets/solid/` |
| 9 | `gizzard`, `solid-js`, `@solidjs/web`; `@solidjs/vite-plugin`, `typescript`; `vite` 8 instead of 6 | `assets/package.json` |
| 10 | `jsx`, `jsxImportSource`, `preserveSymlinks`; no `baseUrl` or `paths`; `solid/**/*` in `include` | `assets/tsconfig.json` |
| 11 | `gizzard(solid)` in `plugins`, and `server.origin` | `assets/vite.config.mjs` |
| 12 | Import `hooks` and `ready`, merge the hooks, `await ready` before `liveSocket.connect()` | `assets/js/app.js` |
| 13 | `@source "../solid";`, or Tailwind drops every class that only a component names | `assets/css/app.css` |
| 14 | `/priv/ssr/` | `.gitignore` |

### Surprises

| Surprise | What it means | Where it went |
|---|---|---|
| `{:lazy_html, only: :test}` in a fresh application, and Gizzard asked for it everywhere | `deps.get` fails. Igniter 0.9.0 has a repair for this conflict that never runs, because `get_deps!` raises first, so `mix igniter.install gizzard` failed on every fresh application | **Fixed**: `lazy_html` is optional, as in LiveView. With `--ssr` the installer removes `only:` |
| `gizzard/vite` could not build beside `phoenix_vite`: Vite merges the top-level `build.rollupOptions.input`, a list, into the server build | **Library defect**: no server bundle, and no development rendering | Fixed |
| The server bundle's directory got a copy of `assets/public/` | Library defect, harmless | Fixed |
| `gizzard/vite` imported `vite` and `@solidjs/vite-plugin` itself. npm links a `file:` dependency, so Node looks for them from `deps/gizzard`, finds none, and Vite cannot load its configuration. It works only where the package is a checkout with its own `node_modules` | **Library defect**: a Hex install could not have built | Fixed: `gizzard(solid)` |
| `install-links=true`, which copies instead of linking, keeps the old copy after the package's version changes: npm says "up to date" | Every `mix deps.update` would leave the old JavaScript | The links stay |
| `phoenix_vite` asks for `vite ^6.3.0` | Gizzard needs 8 | The installer raises it |
| Phoenix's `tsconfig.json` has `baseUrl`, which TypeScript 7 refuses | `tsc` fails | The installer removes Phoenix's `baseUrl` and `paths` |
| `source(none)` in Phoenix's `app.css` | Tailwind classes of a component are not built | The installer adds `@source "../solid"` |
| `MIX_ENV=prod mix assets.deploy` fails on a clean checkout: it runs `config/runtime.exs`, to which `phoenix_vite` adds `cache_static_manifest_latest:`, which reads the manifest that this command builds. It also needs `DATABASE_URL` and `SECRET_KEY_BASE` | A local release build stops. A Dockerfile does not see it, because it copies `runtime.exs` later | Upstream's. The guides say what to run |
| `mix release` packs whatever `priv/` holds, a stale or missing server bundle included | Silent | The guides' order |
| A release's pages name their assets as `https://host/...`, from `url:` in `runtime.exs` | A release tried on a laptop loads no JavaScript. Behind TLS it is right | The guides |
| Phoenix's generated Dockerfile cannot build the application: no Node, `npm install` and `mix compile` before `COPY assets` | The image does not build | The guides give the Dockerfile, the doctor checks it |
| `phoenix_vite`'s layout reads Vite's manifest, so **every page of a test fails** until the assets are built, the generated `page_controller_test` included | `mix test` fails after an install | The installer gives the test endpoint a `:vite` watcher, which does not run |
| Igniter moves a new LiveView out of `live/`, where Phoenix's live reload looks | The browser does not reload on a change | The installer keeps its page there |
| Without a database the development server serves pages and logs connection errors without end | Noise only | |

## The installer

`mix gizzard.install` is [`Gizzard.Setup.Installer`](../../lib/gizzard/setup/installer.ex).
[`test/install/installer_test.exs`](../../test/install/installer_test.exs) runs it with no prompts on three generated
applications: a fresh one, one with an `app.js` of its own, and one with an asset build of its own.

| What it met | What it does |
|---|---|
| The `igniter_new` archive adds Igniter for one command and removes it again. The application was then left with Gizzard modules compiled against it, and **did not compile** | The installer's modules compile with or without Igniter. Running it again takes the same `mix igniter.install` command |
| A module body expands the macros of both branches of an `if`, so `use Igniter.Mix.Task` failed where Igniter was absent | Two whole modules, and `__mix_recompile__?/0` |
| `phoenix_vite.install` cannot run twice, and replaces the asset build | It runs only where there is no Vite configuration, `assets/package.json` or `assets/build.js`. With one of the last two and no Vite, the installer stops and changes nothing (`GZ703`) |
| `phoenix_vite` replaces the root layout's tags only where they are as `mix phx.new` wrote them, and says nothing otherwise | The installer reads the layout afterwards and prints the tags to write (`GZ702`) |

What it cannot do, and prints instead: any line of `app.js`, the Vite configuration or `app.css` whose anchor is not
there (every line of that file then), `package.json` with Solid 1, `tsconfig.json` with another library's JSX or with
comments inside the object, a missing `:browser` pipeline or `html_helpers/0`, and a Dockerfile. It refuses an
umbrella project at its root.

`install-links=true` in `.npmrc` is not supported: npm would copy the package and keep the copy after an upgrade. The
doctor reports it (`GZ805`).

## What was run

On macOS (Apple M4 Max), Elixir 1.20.5, OTP 28, Node 24.22.3, on 2026-12-25:

| Command | Result |
|---|---|
| `mix test.all` | 468 Elixir tests, 984 browser tests (328 in each of Chromium, Firefox and WebKit), lint, format, the example application (11 tests, 12 browser tests), `mix docs` without warnings, the usage rules validated |
| `GIZZARD_LIVE_VIEW=main mix test.all` | The same counts, against LiveView `1.3.0-dev` at `a2024fb5`. The example application stays on LiveView 1.2 |
| `mix test.install` | 18 tests, about 11 minutes |

`mix test` excludes the install tests. `mix test.install` needs the network and ports 4000, 4750 and 5173.

## What no test covers

- **An install from Hex.** Nothing is published. The built package is installed as a path dependency in `deps/`, so
  version resolution from Hex, and what `mix igniter.install gizzard` does there, were not run.
- **A generated application with a database.** No Postgres ran. The application's own tests were run in a
  `--no-ecto` application only.
- **Other shapes of application:** `--no-tailwind`, `--no-esbuild`, umbrellas, an app that already had
  `phoenix_vite` before Gizzard, an `app.ts`, a Vite configuration under another name, a policy that was already
  there, and Bun.
- **Installer paths:** no router (`GZ704`), `phoenix_vite` missing (`GZ703`), a missing `:browser` pipeline or
  `html_helpers/0`, an existing `HelloLive` or `Islands` module, and a `package.json` or `tsconfig.json` that is
  left alone in a generated application. The JSON and text merges have unit tests in `test/gizzard/setup_test.exs`.
- **Doctor checks that nothing breaks on purpose:** old Elixir, LiveView or Node (`GZ801`, `GZ802`, `GZ804`), a
  copied npm package (`GZ805`'s copy case), `--format` with a wrong value, and the doctor against a Node adapter that
  crashes. It does not check `translate_error`, or that `_sort` and `_drop` names match `cast_assoc/3`.
- **`GZ701`,** the message of `gizzard()` without its argument.
- **The generator** with `map:` types in a generated application, and in an application with two islands modules.
- **Guides:** the commands of `examples/demo/commands.sh` are checked to name real Mix tasks, and not run as written.
- **Platforms:** Linux ran the release tests and the container, not the suite. x86_64, Windows, real Safari and
  mobile browsers were not run. The install tests drive Chromium only.
- **`usage_rules.sync`** in an application was run once by hand, and picked up the file and its five sub-rules.

## Before a first public release

- **Name:** `gizzard` was not on Hex on 2026-12-25, and is not reserved.
- **Links:** the package has no repository URL, because there is no remote. Add `links:` and `source_url` in
  `mix.exs`.
- **Versions to support:** Elixir 1.20, LiveView 1.2, Phoenix 1.8 (the installer was run with `phx_new` 1.8.19 only),
  Solid 2.0.6, Node 24. Decide whether to support older ones, and what to do when LiveView 1.3 is released.
- **Unverified:** real Safari, mobile browsers, x86_64, Windows.
- **Upstream, to report:** Igniter 0.9.0's `get_deps!` raises before its own repair of an `only:` conflict;
  `phoenix_vite` 0.6.1's `runtime.exs` line makes `mix assets.deploy` fail on a clean checkout, and its layout makes
  tests fail until the assets are built. Nothing was reported.
- The package's `package.json` still names Gizzard's own development packages. npm does not install them for a linked
  dependency, as was seen, but they could be left out of the published file.
- Follow [RELEASING.md](../../RELEASING.md).

## Unbuilt: phase 8

From section 11 of the design, none of it started: a row transport for large lists (`rows: true`), server rendering
in QuickBEAM, colocated `.tsx` files, page-level context, async props that suspend, a guard against unsaved changes,
browser test helpers (`Gizzard.Test.Browser`) and Volt.

## The container check

Built and run on 2026-12-25 with Colima (Docker 29.2.1, aarch64), in `debian:trixie-20261218-slim` with Node 24.24.0,
from Phoenix's generated Dockerfile with the changes that the deployment guide gives.

| Check | Result |
|---|---|
| The image builds, the release starts, the page is server-rendered and hydrates | Passed |
| A component that renders for ever on the server | The page arrived after 1.0 s without server rendering, `GZ602` in the log, the application kept running and the next page was server-rendered |
| A server bundle that throws at boot | Pages rendered in the browser, `GZ605` once, no restart, still answering 40 s later |
| `mix test test/gizzard/ssr_release_test.exs` for the library, on Linux | 7 of 7 passed. The image needed `procps`, because the test calls `ps` |

Later in the phase the deployment guide's [Dockerfile](../../examples/demo/Dockerfile) built a freshly installed
application, with one added `COPY vendor vendor` for the unpublished package, and its page was server-rendered and
hydrated. Colima was started for both checks and stopped after each. x86_64 was not built.

## Defects found in the library

Each was fixed test first, and each failed an installation into a real application:

| Defect | Test |
|---|---|
| `gizzard/vite` could not build beside `phoenix_vite`'s configuration: the browser's entries joined the server's | `test/gizzard/vite_plugin_test.exs` |
| The server bundle's directory got the application's public files | The same |
| `gizzard/vite` could not load from `deps/gizzard`, where Node finds neither `vite` nor Solid's plugin | The same, with the package outside the repository |
| `lazy_html` was required in every environment, which a fresh `phx.new` application refuses | `test/install/installer_test.exs`, `test/gizzard/ssr_test.exs` |

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 3.4 | `gizzard(solid)`, not `gizzard()`: the application passes `@solidjs/vite-plugin`'s plugin. It still sets `ssr: true` | A package in `deps/` cannot import it. Without the argument it throws `GZ701` |
| 3.4, 9.1 | There is no `gizzard/css`. The installer adds `@source "../solid"` for Tailwind instead | No stylesheet was ever built, and nothing needs one |
| 8 | `lazy_html` is optional, as in LiveView. `--ssr` removes `only:`, and the plug raises `GZ612` without it | See above |
| 9.1 | The installer also writes a page at `/gizzard`, a `:vite` watcher for tests and `/priv/ssr/` in `.gitignore` | The example island needs a page; see the surprises |
| 9.1 | `phoenix_vite.install` runs only for `mix phx.new`'s asset build. `--bun` is not offered. The one flag is `--ssr` | It cannot run twice, and replaces a build |
| 9.2 | A third status, `skip`, for a check that could not be made. It does not fail the command | With no Vite server, rendering through it proves nothing either way |
| 9.2 | Vite writing the client manifest is not checked apart: `gizzard(solid)` sets it | One check for one fix |
| 9.3 | The doctor's codes are `GZ801` to `GZ824`, and reuse `GZ101` and `GZ201`. `--format json` is one line, the last of standard output | Mix prints before it when it compiles a dependency |
| 9.5 | Code goes into the committed documents with `mix guides`, and a test fails when one is stale. `mix docs` builds from them | The documents read the same on a code host and in ExDoc |
| Brief, unit 4 | The generator takes scalars, `list:`, `map:` and `nullable:`. Streams, forms, uploads, events and pushes are written by hand. It uses no Igniter | The `igniter_new` archive removes Igniter after installing |
