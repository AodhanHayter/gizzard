# Changelog

This project follows [Semantic Versioning](https://semver.org). While it is below 1.0, a minor version can change
the API.

## 0.1.0-alpha.5 (2026-12-28)

- **Umbrellas work.** `mix compile`, `mix test` and `mix phx.server` in the root of an umbrella no longer raise in
  Gizzard's compiler, and `mix gizzard.install` sets up the web application of one, which it refused. It takes one more
  step: see [the guide](guides/getting-started.md#umbrellas).
- The source of Gizzard is in `gizzard/` of its repository now. Nothing changes for an application.
- The guide to UI SDK names the package `gizzard_ui`, which copies its components into an application.

## 0.1.0-alpha.4 (2026-12-28)

- **Forms take controls that are not native**, such as those of a component library. A field of `createForm` has
  `hidden()`, `control()` and `set()`, and `createControl` makes an island one field of a form that HEEx renders. See
  [the guide](guides/forms-and-uploads.md#controls-that-are-not-native).
- A guide to [UI SDK components](guides/ui-sdk.md), with a select, a combobox and a dialog to copy. Gizzard does not
  depend on UI SDK.
- The guide to events says what keeps an optimistic change from flickering.
- The example application has a seat map, a team board and a monitor of the BEAM, each beside the same page in plain LiveView.

## 0.1.0-alpha.3 (2026-12-27)

- **The installer stops before files of yours are lost.** Vite's build empties `priv/static/`, and dotfiles such as
  `.well-known/assetlinks.json` and your own files in `priv/static/assets/` were not moved out of it. Files behind a
  link were taken out of the directory that it leads to, files in `priv/ssr/` were deleted too, and uploads that git
  ignores were moved to where it does not. The installer now stops with `GZ703` before it changes a file, names these files
  and says what to do with each. It also stops after `mix phx.digest`, whose copies it moved for good, and names a `.gz` of
  yours that `mix phx.digest.clean --all` would delete with them. It stops too where git fails and
  cannot say what it ignores. If you installed an earlier version, run `mix gizzard.doctor` before the next build, and
  look for lost files in version control or a backup.
- `mix gizzard.doctor` names the files in `priv/static/` that the next build with Vite deletes (`GZ826`). After a build
  it cannot tell them from files that a plugin of Vite writes, so it names both and does not fail. It also finds an
  endpoint that still starts esbuild in place of the Vite that its layout asks for (`GZ827`).
- A second run of the installer names what an earlier run that stopped halfway has left: files that were not moved, old
  watchers and a missing route. It called such an application installed.
- `mix gizzard.install` says that `phoenix_vite` is missing (`GZ703`). It crashed with a `FunctionClauseError`.
- The installer works in an application without `assets/vendor/topbar.js`, where it stopped halfway with a `File.Error`.
  It keeps a `topbar.js` that you changed, and says that `app.js` now loads the npm package.
- The installer creates a missing `.gitignore` in an application of Phoenix 1.8 too, which it refused without a code. An
  `islands.ex` or a `hello_live.ex` with another module in it is refused with `GZ704` and what to do.
- In an umbrella the installer says that it does not support one yet (`GZ704`), and exits with status 1 in the root too.
  It blamed the esbuild configuration and gave advice that failed. `mix gizzard.doctor` no longer crashes in the root.
- A second run without `--ssr` no longer says that islands render in the browser where they render on the server.
- The resources in the Ash guide are as `mix format` writes them in an Ash application.
- The installer stops with `GZ703` where `config/dev.exs` sets `static_url`, which it replaced without a word.
- What a refusal says about undoing works in an application that is not committed yet, and leaves nothing in `mix.lock`.
- The installer says that Gizzard is installed only if the tasks that it runs, such as `npm install`, do not fail.
- The installer checks that it can write to every file and directory that it changes, and stops with the new `GZ705` if
  not. Before, `mix igniter.install` left the application half changed and exited with 0. It still does where a write
  fails for another reason, such as a full disk.

## 0.1.0-alpha.2 (2026-12-27)

- The steps to set Gizzard up by hand are complete: how to get Vite, commands for the npm packages, a whole islands
  module, a page with its route, the test endpoint's watcher and `translate_error`. They also say what an application
  from Phoenix 1.7 needs, with Tailwind 3 or 4, and what to do with a `tsconfig.json` of your own.
- The server rendering guide says that `lazy_html` must be a dependency without `only: :test` and where the plug goes,
  and its line for `config/dev.exs` compiles when it is copied.
- The documentation of `Gizzard.SSR` shows the plug without a nonce first, and says what `nonce:` needs.
- The pages in the guides on streams, forms and Ash no longer use an island that only the example application has.
- The Dockerfile of the deployment guide no longer names a requirement that Hex cannot resolve.
- `mix igniter.install gizzard` and `mix gizzard.install` exit with status 1 when the installer refuses an application
  (`GZ703`, `GZ704`). They exited with 0.
- A refusal no longer says that nothing was written. It says that `mix igniter.install` may have added `gizzard` and
  `phoenix_vite` before, and how to undo that.
- The installer no longer crashes with a `SyntaxError` in an application without `assets/tsconfig.json`, which Phoenix
  1.7 does not write, or without a `.gitignore`.
- The installer keeps an `assets/solid/Hello.tsx` that is there already. It replaced it with the example.

## 0.1.0-alpha.1 (2026-12-27)

The first release, an alpha: the API can still change before 0.1.0.

- Islands declared in Elixir with `use Gizzard`: `attr` widened to the types of a browser, `event` with typed
  replies, `push`, `slot` and `solid`. A declaration is the list of what may leave the server.
- TypeScript generated from the declarations, checked with `tsc`.
- LiveView streams and HEEx slots inside islands.
- Forms of Ecto changesets, plain params and AshPhoenix forms with `createForm`, and uploads with `createUpload`.
- Server rendering with `plug Gizzard.SSR`, through Vite in development and a pool of Node processes in a release.
- `mix gizzard.install` (with `mix igniter.install gizzard`), `mix gizzard.gen.island`, `mix gizzard.doctor`,
  `mix gizzard.types` and `mix gizzard.list`.
- `Gizzard.Test` for tests without a browser, and usage rules for coding agents.
- Every error and warning has a stable `GZ` code.
- Works with Phoenix from 1.7.21, LiveView from 1.2.18, Ecto from 3.12, Ash from 3.33.10 with AshPhoenix from 2.3.27,
  Igniter from 0.6.18, `lazy_html` from 0.1.13, Solid from 2.0.0 and Vite from 8.0. The tests run with the oldest and
  with the newest of each.
