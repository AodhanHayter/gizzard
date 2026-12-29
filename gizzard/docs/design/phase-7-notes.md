# Phase 7 notes

Phase 7 makes installing Gizzard into a real Phoenix application work: the installer, the doctor, the generator, the
example application, the guides, the usage rules and a package that can be published. Nothing was published. The
licence is MIT.

This file records the baseline and its surprises, the container check, the defects found in the library, where the
code differs from [core.md](core.md), what the installer cannot do, what no test covers, what is left before a first
release and what of phase 8 is unbuilt. An independent review before the merge found 18 defects. The last section,
[Review fixes](#review-fixes), has each of them, and which application shapes the installer takes.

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
[`test/install/installer_test.exs`](../../test/install/installer_test.exs) runs it with no prompts on four generated
applications: a fresh one, one with an `app.js` of its own, one with an asset build of its own, and one with a Vite
setup of its own. [`test/gizzard/installer_shapes_test.exs`](../../test/gizzard/installer_shapes_test.exs) runs it in
memory on many more, in the normal `mix test`.

| What it met | What it does |
|---|---|
| The `igniter_new` archive adds Igniter for one command and removes it again. The application was then left with Gizzard modules compiled against it, and **did not compile** | The installer's modules compile with or without Igniter. Running it again takes the same `mix igniter.install` command |
| A module body expands the macros of both branches of an `if`, so `use Igniter.Mix.Task` failed where Igniter was absent | Two whole modules, and `__mix_recompile__?/0` |
| `phoenix_vite.install` cannot run twice, and replaces the asset build | It runs only for the build that `mix phx.new` writes, which [`Gizzard.Setup.Build`](../../lib/gizzard/setup/build.ex) recognises by its configuration, watchers and aliases. For another build without Vite in `assets/`, the installer stops and changes no file (`GZ703`) |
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

After the [review fixes](#review-fixes), on the same machine and against LiveView 1.2 only: `mix test.all` with 577
Elixir tests and the same browser and example counts, and `mix test.install` with 19 tests in 13 minutes.

`mix test` excludes the install tests. `mix test.install` needs the network and ports 4000, 4750, 5173 and 5200.

## What no test covers

- **An install from Hex.** Nothing is published. The built package is installed as a path dependency in `deps/`, so
  version resolution from Hex, and what `mix igniter.install gizzard` does there, were not run.
- **A generated application with a database.** No Postgres ran. The application's own tests were run in a
  `--no-ecto` application only.
- **Other shapes of application:** the list is in [Review fixes](#which-shapes-the-installer-takes).
- **Installer paths:** `phoenix_vite` missing (`GZ703`), a missing `html_helpers/0`, an existing `HelloLive` or
  `Islands` module, and a `package.json` or `tsconfig.json` that is left alone in a generated application. The JSON
  and text merges have unit tests in `test/gizzard/setup_test.exs`.
- **Doctor checks that nothing breaks on purpose:** old Elixir, LiveView or Node (`GZ801`, `GZ802`, `GZ804`), a
  copied npm package (`GZ805`'s copy case), the `skip` for an island that fails on sample values, `--format` with a wrong value, and the doctor against a Node adapter that
  crashes. It does not check `translate_error`, or that `_sort` and `_drop` names match `cast_assoc/3`.
- **`GZ701`,** the message of `gizzard()` without its argument.
- **The generator** with `map:` types in a generated application, and in an application with two islands modules.
- **Guides:** the commands of `examples/demo/commands.sh` are checked to name real Mix tasks, and not run as written.
- **Platforms:** Linux ran the release tests and the container, not the suite. x86_64, Windows, real Safari and
  mobile browsers were not run. The install tests drive Chromium only.
- **`usage_rules.sync`** in an application was run once by hand, and picked up the file and its five sub-rules.

## Before a first public release

- **Name:** `gizzard` was not on Hex on 2026-12-25, and is not reserved.
- **Links:** the source is at <https://github.com/AodhanHayter/gizzard>. The package and the documentation link to the
  tag `v<version>`, so push the tag before the package is published.
- **Versions to support:** [the oldest versions that work](#the-oldest-versions-that-work) are decided. The installer
  was run on what `phx_new` 1.8.19 writes only. Elixir 1.20 and Node 24 were not lowered. Decide what to do when
  LiveView 1.3 is released.
- **Unverified:** real Safari, mobile browsers, x86_64, Windows.
- **Upstream, to report:** Igniter 0.9.0's `get_deps!` raises before its own repair of an `only:` conflict;
  `phoenix_vite` 0.6.1's `runtime.exs` line makes `mix assets.deploy` fail on a clean checkout, and its layout makes
  tests fail until the assets are built. Nothing was reported.
- The package's `package.json` still names Gizzard's own development packages. npm does not install them for a linked
  dependency, as was seen, but they could be left out of the published file.
- Follow [RELEASING.md](../../../RELEASING.md).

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

Later in the phase the deployment guide's [Dockerfile](../../../examples/demo/Dockerfile) built a freshly installed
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
| 9.3 | The doctor's codes are `GZ801` to `GZ825`, and reuse `GZ101` and `GZ201`. `--format json` is one line, the last of standard output | Mix prints before it when it compiles a dependency |
| 9.5 | Code goes into the committed documents with `mix guides`, and a test fails when one is stale. `mix docs` builds from them | The documents read the same on a code host and in ExDoc |
| Brief, unit 4 | The generator takes scalars, `list:`, `map:` and `nullable:`. Streams, forms, uploads, events and pushes are written by hand. It uses no Igniter | The `igniter_new` archive removes Igniter after installing |

## Review fixes

An independent review of the finished phase found 3 blockers, 6 major and 9 minor defects. Every fix serves one rule:
**the installer and the doctor never lie.** The installer changes a file completely, or adds nothing to it and prints
the lines. It stops where something of the application's own would be lost. The doctor says `ok` for what it read or
ran, `skip` with the reason where the text does not decide, and `FAIL` only where it is sure.

Each defect was run on the code before the fix, with the tests below, and all 18 reproduced. "Shapes" is
[`installer_shapes_test.exs`](../../test/gizzard/installer_shapes_test.exs), "doctor shapes" is
[`doctor_shapes_test.exs`](../../test/gizzard/doctor_shapes_test.exs) and "project" is
[`mix_project_test.exs`](../../test/gizzard/mix_project_test.exs), which runs the real tasks.

| # | Finding | Fix | Test |
|---|---|---|---|
| 1 | An import over several lines got the new imports between its braces | Whole statements are read, and the lines go after the last one, or are printed | Shapes: "whose imports go after an import of several lines (1)" |
| 2 | An application from Phoenix 1.7 lost its scripts, and nobody said so | Any layout that does not load Vite's files after the move is named, with the tags to write. The doctor reads the layout the same way (`GZ814`) | Shapes: "that Phoenix 1.7 generated". Doctor shapes: "GZ814" |
| 3 | A custom asset build was replaced | `Gizzard.Setup.Build` compares each argument, watcher and alias with what the generator writes, and the installer stops with `GZ703` and names the first difference | Shapes: "builds its assets its own way is refused (3)" |
| 4 | A router without `:browser` no longer compiled | The page has no route then, and the line is printed | Shapes: "without a :browser pipeline (4)" |
| 5 | "Gizzard is installed" without its npm packages, and Vite raised in silence | `npm install` is queued when `package.json` changed or the package is missing, and for another package manager it is printed. A raised major version is said | Shapes: the three tests with "(5)" |
| 6 | `--ssr` wrote port 5173 whatever Vite's port was | The port of the configuration is used. Where the text does not give it, the line is printed | Shapes: the three tests with "(6)" |
| 7 | A missing variable in `runtime.exs` was "does not compile" | `GZ825`, a `skip`, or a `FAIL` where the file itself is wrong. The compiled code is still checked | Project: "tells a config/runtime.exs that raises". Doctor shapes: "GZ825" |
| 8 | Production with the plug and no adapter passed | `GZ817` fails | Doctor shapes: "in production without an adapter fails GZ817 (8)". `test/install/doctor_test.exs` |
| 9 | Working setups failed `GZ809`, `GZ810`, `GZ821` and `GZ822` | Names, `Object.assign` and other files are followed. Dockerfiles without `mix` are left out, and stages are followed. The rest is a `skip` | Doctor shapes: "on an entry file that works (9)" and "a Dockerfile (9)" |
| 10 | `gizzard()` and `plugins` in shorthand passed as set up | The argument is needed, and only `plugins` of the exported object counts | Shapes: "with an empty `gizzard()`" and the three after it. Doctor shapes: "GZ807" |
| 11 | `const { ready } = ...` was declared twice, and `{...options}` replaced the hooks | A name that is used at all is taken, and options with a spread are not edited | Shapes: "an app.js that Gizzard's lines do not fit" |
| 12 | `app.ts` without Vite gave a message of Igniter's | `GZ703` | Shapes: "with app.ts" |
| 13 | "Changed nothing" was not always true | "Added nothing to" a file, "stopped and changed no file", and what `mix igniter.install` had added before | Shapes: `assert_refused` in every refusal |
| 14 | `GZ812` failed `:gizzard` before `:elixir` | The place is not checked | Project: "passes :gizzard listed before :elixir" |
| 15 | The generator took `node` and `def` | `GZ901`, with another name | `generator_test.exs`: "refuses an island with a name that Elixir has" |
| 16 | A failed `mix gizzard.types` ended in a `MatchError` | `GZ904` says which files were written | Project: "whose types cannot be written" |
| 17 | `core.md` named `gizzard()` and `gizzard/css` | Corrected | None |
| 18 | Four untrue or missing statements in the documents | Corrected. `docs/codes.md` is true since finding 8 is fixed | `guides_test.exs` also finds blocks behind `~~~`, `<pre>` and an indentation |

### Found while fixing

- An application generated with `--no-tailwind` has its stylesheets in `priv/static/`, which Vite's build empties, and
  the layout asked Vite's manifest for a file that is not in it. It is refused.
- Tailwind 3 of Phoenix 1.7 was replaced by Tailwind 4 with the old `app.css`. It is refused.
- An application whose endpoint has no LiveView socket made `phoenix_vite.install` raise. It is refused, as is any
  other application that makes it raise.
- The doctor took any `ready.then(...)`, and an `await ready` inside another function, as proof that the connect
  waits.
- Without Gizzard's Vite plugin but with Solid's own, the installer would have applied Solid's twice.
- `GZ803` to `GZ806`, `GZ808`, `GZ812`, `GZ818`, `GZ819` and `GZ820` failed setups that can work: npm workspaces,
  Bun, an own `tsconfig.json` for `assets/solid/`, an application without colocated code, and a component that
  refuses the doctor's sample values.

### Which shapes the installer takes

Most of these ran in memory only, where no package is installed and no page is opened. A fresh application, one with
an `app.js` of its own and one with a Vite setup of its own were also built and opened in a browser.

**An application with a Vite setup of its own is supported**, if the configuration and `package.json` are in
`assets/`. It is kept, whoever wrote it. `mix igniter.install` adds `phoenix_vite` to `mix.exs` all the same, because
Igniter reads `adds_deps` before it runs anything, and the installer says that it can be removed. A setup in the
project's root is not supported: the plugin finds `solid/gizzard.gen.ts` under Vite's root. The installer stops, and
the getting started guide has the steps by hand.

| Shape | Outcome |
|---|---|
| `mix phx.new` 1.8.19, with every default, or without Ecto, mailer, gettext and dashboard | Installed |
| Vite in `assets/`, by `phoenix_vite` or by hand, with `app.js` or `app.ts` | Installed, and kept |
| The same with pnpm, Yarn or Bun | Installed, and the install of the packages is printed |
| The same with a port from a variable, or TLS, and `--ssr` | Installed, and the lines for the port are printed |
| Phoenix 1.7 with Tailwind 4, as rebuilt from the generator of 1.7.21 | Installed, and the layout's tags are printed |
| No `:browser` pipeline | Installed, and the route and the plug are printed |
| `app.js` or a Vite configuration without a place for a line | Installed, and the lines of that file are printed |
| Tailwind 3; `--no-tailwind`; `app.ts` without Vite; other arguments, entries, profiles or variables of esbuild and Tailwind; another watcher; another step in an `assets.*` alias; the `bun` package; `package.json` or Vite in the project's root; `assets/package.json` or `assets/build.js` without Vite | Refused, `GZ703` |
| `--no-esbuild`, `--no-assets`, no router, no endpoint of the router, no LiveView socket | Refused, `GZ704` |

**Not tested:** umbrella applications (a child has its esbuild configuration outside, so it should be refused),
several routers or endpoints, npm workspaces, Windows, an install from Hex, a
`topbar.js` that was changed (`phoenix_vite` replaces it by the npm package), and an application that sends other
files from `priv/static/` (`phoenix_vite` moves them to `assets/public/`, which the installer says).

### The oldest versions that work

The requirements were loosened on 2026-12-26, on branch `loosen-deps`. `GIZZARD_DEPS=oldest` runs the suites with the
oldest version of everything that `mix.exs` has a requirement for, from the table `@oldest` there, and with the oldest
that `peerDependencies` allows. `package_test.exs` fails when the table and a requirement disagree. The generated
applications and a copy of the example application get these versions in their `mix.lock`, which Hex does not change,
so there Gizzard's real requirements are tested.

Run one after another on the machine above, each with exit status 0:

| Command | With the newest | With `GIZZARD_DEPS=oldest` |
|---|---|---|
| `mix test.all` | 578 Elixir tests, 984 browser tests in three engines, 11 tests and 12 browser tests of the example | The same counts |
| `mix test.install` | 19 tests | 19 tests |

Each floor is the oldest version that passes everything, or a newer one for the reason given. "Fails below" names
what a run of the version below it showed.

| Dependency | Before | Now | Evidence for the floor |
|---|---|---|---|
| `phoenix` | `~> 1.8` | `~> 1.7 and >= 1.7.21` | Fails below: with 1.7.20, 20 browser tests, all about a rejoin. Its client drops a connect that follows a disconnect at once, which 1.7.21 fixed. 1.8.0 passes in Chromium too |
| `phoenix_live_view` | `~> 1.2` | `~> 1.2 and >= 1.2.18` | **Raised.** Fails below 1.2.12: a slot in a locked form stops the page (4 tests). With 1.2.5, `Link` and `<.link>` also disagree on a URL. 1.2.12 and 1.2.17 pass in Chromium. 1.2.14 to 1.2.17 fix a way around `on_mount`, script injection and an upload that uses up the memory. 1.2.18 is one day newer than 1.2.17, and the one that every LiveView behaviour in these notes was checked on |
| `phoenix_html` | Not declared | `~> 3.3 or ~> 4.0` | LiveView's own range, so nobody is refused. 3.3.0 passes. 4.0.0 has no `action` in its form, for which LiveView's own `to_form(form, action: ...)` raises |
| `plug` | Not declared | `~> 1.15` | LiveView's own range |
| `lazy_html` | `~> 0.1` | `~> 0.1.13` | CVE-2026-92106, see below |
| `telemetry` | `~> 1.0` | The same | 1.0.0 passes |
| `decimal` | `~> 2.0 or ~> 3.0` | The same | 2.0.0 passes. See below for CVE-2026-32686 |
| `igniter` | `~> 0.9` | `~> 0.6 and >= 0.6.18` | Fails below: `mix igniter.install` never ends with 0.6.16. `igniter_new` 0.5.35 calls `Igniter.CopiedTasks`, which 0.6.18 added, and starts anew when it is not there. The tests in memory pass with 0.6.16 |
| `ecto` | `~> 3.15` | `~> 3.12` | Fails below: with 3.11.2 the type of a parameterized column, such as an `Ecto.Enum`, is not found (2 tests). Ash asks for 3.14 itself |
| `ash` | `~> 3.42` | `~> 3.33 and >= 3.33.10` | Fails below: 3.33.9 loses the row of an error in a list of a form. See below for the field policies |
| `ash_phoenix` | `~> 2.3`, tests only | `~> 2.3 and >= 2.3.27`, optional | Fails below: with 2.3.26, rows of a list that are moved or removed get mixed up, without an error (4 browser tests). So an application must not have it unnoticed, and it is a requirement of the package now |
| `phoenix_ecto`, tests | `~> 4.7` | `~> 4.4 and >= 4.4.3` | 4.4.3 passes. Older ones were not run |
| `solid-js`, `@solidjs/web` | `^2.0.6` | `^2.0.0` | 2.0.0 passes, also with `@solidjs/signals` and `@solidjs/compiler` 2.0.0 |
| `@solidjs/vite-plugin` | `^3.0.1` | `^3.0.0` | 3.0.0 passes |
| `vite` | `^8.0.0` | The same | 8.0.0 passes. `@solidjs/vite-plugin` 3 takes no older one |

`bandit` from 1.0.0, `simple_sat` from 0.1.1, `phoenix_vite` from 0.6.0, `ex_doc` from 0.40.0 and `usage_rules` from
1.3.1 pass too. `usage_rules` 1.3.0 does not find `ex_doc`, so its validation fails. `credo` and `phx_new` ask for the version in use: no application gets them from Gizzard.

**What a floor promises.** Many versions in these ranges have security advisories. A floor is raised for one where
Gizzard would break its own promise, that only what a declaration names leaves the server, or where the operator set
it. The rest concern an application with or without Gizzard, and `mix deps.get` and `mix hex.audit` print them. Only
the newest Ash, 3.43.0, has none.

**Ash and field policies.** The browser gets a forbidden field of an embedded resource, in plain, with Ash 3.21.0,
3.21.3, 3.22.2 and 3.23.1. With 3.24.7 and newer the tests find no such value. 3.27.0 applies field policies to every
composite type, and is the limit that no later change may go below. Up to 3.29.3 a read of a list of embedded
resources by an actor who may not see all of it raises. 3.30.0 fixes that. `Ash.Query.Aggregate.aggregate_type/2` is
in every version from 3.21.0 with the same arguments and result, and `Ash.Info.Manifest`, which is in 3.27.0 and not
in 3.24.0, is not used by Gizzard. Three later fixes are near this: records that `Ash.update_many` returns can hold a
field that a policy hides (CVE-2026-155842, fixed in 3.43.0), as can those of other bulk actions for private
attributes (CVE-2026-140865) and of a `:struct` type (CVE-2026-154312). The last two concern private attributes, which
Gizzard never sends. An application that puts what `Ash.update_many` returns in a prop needs 3.43.0.

**`lazy_html` and CVE-2026-92106.** The hole is real: before 0.1.13, `LazyHTML.to_html/2` writes the text of a
`<style>` or `<script>` in SVG or MathML without escaping it, so that HTML which was parsed, filtered and written
again can run a script. The SSR plug is not exposed: it reads tags and attributes with `to_tree/1`, and splices the
islands into the bytes of the original response. `Gizzard.Test` calls `to_html/1` on a slot, for a test to compare,
and no browser sees that. The floor protects the rest of the application, which has the same package.

**`decimal` and CVE-2026-32686.** Before 3.0.0 a number such as `1e1000000000` is parsed, and writing it out uses up
the memory. Gizzard writes a decimal with `Decimal.to_string(value, :normal)`, as HEEx does, so a form field of that
type is exposed as it is without an island: with 2.0.0 both wrote 10 MB for the 10 characters `1e10000000`. A floor of
3.0 would refuse every application with Ecto before 3.13.6, so it was not raised.
