# Changelog

This project follows [Semantic Versioning](https://semver.org). While it is below 1.0, a minor version can change
the API.

## Unreleased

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
