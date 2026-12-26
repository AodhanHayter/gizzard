# Releasing

Nothing has been published yet. These are the steps for a release, run inside `devenv shell`.

1. Set the version in `mix.exs` and in `package.json`. They must be the same: `mix gizzard.doctor` compares the two
   in an application, and a test compares them here.
2. Move the entries of `CHANGELOG.md` under the version, with its date.
3. Run every check:
   - `mix test.all`
   - `GIZZARD_LIVE_VIEW=main mix test.all`, never at the same time as the first
   - `mix test.install`, which also installs the built package into a generated application
4. Build the package and look at what it holds: `mix hex.build --unpack -o tmp/package`. The alias runs `npm ci`
   and `npm run build` first, so `priv/static/` has the JavaScript and its type declarations. Delete `tmp/package`
   afterwards.
5. Commit and tag.
6. Publish: `mix hex.publish`. The alias builds the JavaScript again first. Do not publish with another command.

Before the first release, decide the items under "Before a first public release" in
[docs/design/phase-7-notes.md](docs/design/phase-7-notes.md).

The npm side needs no publishing. An application's `package.json` names the Hex package's own files, as
`file:../deps/gizzard`, so the JavaScript and the Elixir code are always one version. `package.json` is
`"private": true`, so `npm publish` refuses it.
