# Changelog

This project follows [Semantic Versioning](https://semver.org). While it is below 1.0, a minor version can change
the API.

## 0.1.0 (not yet released)

The first release.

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
