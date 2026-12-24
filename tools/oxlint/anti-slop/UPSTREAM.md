# Upstream

- Source: https://github.com/dmmulroy/anti-slop (MIT, see `LICENSE`)
- Commit: `63dbb09f73438e550a6991dc6d778f979ffbf183`, copied on 2026-12-24.
- Copied unchanged from `src/`: `rules/no-runtime-typeof.ts`, `rules/no-unknown-parameters.ts`, `shared/function-parameters.ts`.
- Written here: `index.ts`, which registers only those two rules.

`@cloudflare/oxlint-config` supplies the anti-slop rules it has adopted, under the `quality` plugin. These two are not in it. This is vendored code that Gizzard owns. `@oxlint/plugins` must stay at the same exact version as `oxlint` in `package.json`.
