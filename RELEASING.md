# Releasing

Each package has a version, a changelog and a tag of its own. Run the steps inside `devenv shell`, **in the directory
of the package**: `mix hex.publish` publishes the one that it is run in.

## `gizzard`

Paths are from `gizzard/`.

1. Set the version in `mix.exs` and in `package.json`. They must be the same: `mix gizzard.doctor` compares the two
   in an application, and a test compares them here. Set it in `{:gizzard, "~> …"}` of `guides/getting-started.md` too,
   which a test compares as well.
2. Move the entries of `CHANGELOG.md` under the version, with its date.
3. Run every check:
   - `mix test.all`
   - `GIZZARD_LIVE_VIEW=main mix test.all`, never at the same time as the first
   - `mix test.install`, which also installs the built package into a generated application
   - `GIZZARD_DEPS=oldest mix test.all` and `GIZZARD_DEPS=oldest mix test.install`, which prove the lower end of each
     requirement. If one fails, raise that requirement and its version in `@oldest` together, both in `mix.exs`

   Before them, run `mix deps.update --all` and `mix hex.outdated`, so that the first runs prove the upper end.
4. Build the package and look at what it holds: `mix hex.build --unpack -o tmp/package`. The alias runs `npm ci`
   and `npm run build` first, so `priv/static/` has the JavaScript and its type declarations. Delete `tmp/package`
   afterwards.
5. Commit, tag the version with a `v` before it, as `v0.1.0-alpha.1`, and push both to
   [github.com/AodhanHayter/gizzard](https://github.com/AodhanHayter/gizzard). The documentation and the package link to
   the files of that tag.
6. Publish: `mix hex.publish`. The alias builds the JavaScript again first. Do not publish with another command.

The npm side needs no publishing. An application's `package.json` names the Hex package's own files, as
`file:../deps/gizzard`, so the JavaScript and the Elixir code are always one version. `package.json` is
`"private": true`, so `npm publish` refuses it.

## `gizzard_ui`

It needs no release when Gizzard has one. Paths are from `gizzard_ui/`.

1. Set the version in `mix.exs`, in `README.md` and in `../gizzard/guides/ui-sdk.md`, which a test compares, and date
   the entries of `CHANGELOG.md`.
2. Run `mix test.ui_sdk` in `gizzard/`. If the components need something new of Gizzard, release Gizzard first, and
   raise the requirement in `mix.exs`: the test installs Gizzard from Hex.
3. Commit, tag the version with `gizzard_ui-v` before it, as `gizzard_ui-v0.1.0-alpha.1`, and push both.
4. Publish: `mix hex.publish`.
