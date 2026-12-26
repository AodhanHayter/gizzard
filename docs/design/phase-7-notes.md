# Phase 7 notes

Phase 7 makes installing Gizzard into a real Phoenix application work: the installer, the doctor, the generator, the
example application, the guides, the usage rules and a package that can be published. Nothing was published.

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
comments inside the object, a missing `:browser` pipeline or `html_helpers/0`, and a Dockerfile.

## The container check

Built and run on 2026-12-25 with Colima (Docker 29.2.1, aarch64), in `debian:trixie-20261218-slim` with Node 24.24.0,
from Phoenix's generated Dockerfile with the changes that the deployment guide gives.

| Check | Result |
|---|---|
| The image builds, the release starts, the page is server-rendered and hydrates | Passed |
| A component that renders for ever on the server | The page arrived after 1.0 s without server rendering, `GZ602` in the log, the application kept running and the next page was server-rendered |
| A server bundle that throws at boot | Pages rendered in the browser, `GZ605` once, no restart, still answering 40 s later |
| `mix test test/gizzard/ssr_release_test.exs` for the library, on Linux | 7 of 7 passed. The image needed `procps`, because the test calls `ps` |

x86_64 was not built.
