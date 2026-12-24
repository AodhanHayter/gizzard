# Gizzard

Gizzard is an Elixir library that puts [SolidJS](https://www.solidjs.com) 2 components, called islands, inside
[Phoenix LiveView](https://hexdocs.pm/phoenix_live_view) pages. The server owns the data, LiveView sends the
changes, and Solid updates only the parts of the DOM that changed.

> **Pre-release. Do not use it in an application.** This repository holds the runtime skeleton: an encoder that
> sends only declared fields, the host markup, the browser runtime and a Vite plugin. There are no macros,
> generated TypeScript, events, streams, slots, forms, production server rendering or Hex package yet. You
> write each host component and the island registry by hand.

The design is in [docs/design/core.md](docs/design/core.md). What the skeleton does differently, what no test
covers and what is still at risk are in [docs/design/phase-1-notes.md](docs/design/phase-1-notes.md).

## Run all the tests

You need [devenv](https://devenv.sh), which supplies Elixir, and Node 24 or later on your `PATH`, which it does
not supply. Port 4747 must be free.

```sh
devenv shell -- mix test.all
```

From a clean checkout, that command:

1. fetches the Elixir dependencies and runs the Elixir tests;
2. installs the npm packages, and the Chromium, Firefox and WebKit builds that Playwright drives;
3. compiles the JavaScript package to `priv/static/`;
4. runs `npm run lint` (oxlint, which also type-checks) and `npm run fmt:check` (oxfmt);
5. builds the test application and runs the browser suite against it in the three browsers.

## Run one part

| Command (inside `devenv shell`) | What it does |
|---|---|
| `mix test` | The Elixir tests |
| `mix test.browser` | Steps 2 to 5 |
| `npm run lint` | Lint and type-check every TypeScript file |
| `npm run fmt` | Format every TypeScript and JavaScript file |
| `npx playwright test hydrate` | One browser spec. Run `npm run build` and `npm run build:test-app` first |

The property test in `test/browser/probe.spec.ts` picks a new seed on each run. A failure prints it. To run the
same sequence again, set `GIZZARD_SEED` to that number.
