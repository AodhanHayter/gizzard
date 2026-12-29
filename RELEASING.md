# Releasing

Each package has a version, a changelog and a tag of its own. Pushing the tag releases the package:
[`.github/workflows/release.yml`](.github/workflows/release.yml) checks that the tag is on `master` and has the version
and the dated changelog entry of the package, runs its suites, and hands it to Hex with its documentation. If a
suite fails, Hex gets nothing.

**Then approve it.** Hex keeps the release private until a maintainer approves it under
[Staged releases](https://hex.pm/dashboard/staged-releases) with a two-factor code, and drops it after seven days. The
workflow is green before that, and its summary has the link. The setting is **Settings > Staged publishing** of each
package.

To run the suites on GitHub before there is a tag, start the workflow by hand, which never publishes:
`gh workflow run release.yml -f package=gizzard`.

The workflow has no key. hex.pm trusts it by name, under **Settings > Workload identities** of each package:

| Field | Value |
| --- | --- |
| Repository | `AodhanHayter/gizzard` |
| Workflow | `release.yml` |
| Environment | `hex` |

The environment `hex` of the repository on GitHub accepts only the tags `v*` and `gizzard_ui-v*`. A package that is not
on Hex yet has to be published once by hand, with `mix hex.publish` in its directory.

Run the steps below inside `devenv shell`, in the directory of the package.

## `gizzard`

Paths are from `gizzard/`.

1. Set the version in `mix.exs` and in `package.json`. They must be the same: `mix gizzard.doctor` compares the two
   in an application, and a test compares them here. Set it in `{:gizzard, "~> …"}` of `guides/getting-started.md` too,
   which a test compares as well.
2. Move the entries of `CHANGELOG.md` under the version, with its date.
3. Run every check, here or with the workflow:
   - `mix test.all`
   - `GIZZARD_LIVE_VIEW=main mix test.all`, never at the same time as the first
   - `mix test.install`, which also installs the built package into a generated application
   - `GIZZARD_DEPS=oldest mix test.all` and `GIZZARD_DEPS=oldest mix test.install`, which prove the lower end of each
     requirement. If one fails, raise that requirement and its version in `@oldest` together, both in `mix.exs`

   Before them, run `mix deps.update --all` and `mix hex.outdated`, so that the first runs prove the upper end.
4. Build the package and look at what it holds: `mix hex.build --unpack -o tmp/package`. The alias runs `npm ci`
   and `npm run build` first, so `priv/static/` has the JavaScript and its type declarations. Delete `tmp/package`
   afterwards.
5. Commit and push `master` to [github.com/AodhanHayter/gizzard](https://github.com/AodhanHayter/gizzard).
6. Tag the commit with a `v` before the version, as `v0.1.0-alpha.1`, and push the tag. The
   documentation and the package link to the files of that tag.
7. When the workflow is green, approve the release on hex.pm.

The npm side needs no publishing. An application's `package.json` names the Hex package's own files, as
`file:../deps/gizzard`, so the JavaScript and the Elixir code are always one version. `package.json` is
`"private": true`, so `npm publish` refuses it.

## `gizzard_ui`

It needs no release when Gizzard has one. Paths are from `gizzard_ui/`.

1. Set the version in `mix.exs`, in `README.md` and in `../gizzard/guides/ui-sdk.md`, which a test compares, and date
   the entries of `CHANGELOG.md`.
2. Run `mix test.ui_sdk` in `gizzard/`. If the components need something new of Gizzard, release Gizzard first, and
   raise the requirement in `mix.exs`: the test installs Gizzard from Hex.
3. Commit and push `master`.
4. Tag the commit with `gizzard_ui-v` before the version, as `gizzard_ui-v0.1.0-alpha.1`, and push the tag.
5. When the workflow is green, approve the release on hex.pm.
