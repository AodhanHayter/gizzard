# Gizzard verification map

This directory is the maintained source for verifying what a user of Gizzard can observe. Read this index before driving, then use the matching feature file as the recipe.

| Feature | File | Entry points |
|---|---|---|
| Props reach an island and update it | [props-and-updates.md](props-and-updates.md) | `/toggle`, `/rows`, `/probe` |
| Server-rendered islands hydrate | [hydration.md](hydration.md) | `/ssr`, `/ssr/layouts`, `/ssr/nested`, `/ssr/deferred`, `/ssr/ash` |
| Server rendering and its failures | [server-rendering.md](server-rendering.md) | `/ssr/server-only`, `/ssr?csp=strict` |
| An island's failure or removal does not affect the others | [isolation-and-lifecycle.md](isolation-and-lifecycle.md) | `/isolation`, `/toggle`, `/stale` |
| Only declared fields leave the server | [safe-encoding.md](safe-encoding.md) | `/ash`, `/ssr/ash` |
| The declaration drives the component, the types and the tools | [declaration-and-types.md](declaration-and-types.md) | `mix gizzard.list`, `mix gizzard.types`, `mix compile` |
| An island talks to its LiveView | [events-and-pushes.md](events-and-pushes.md) | `/panels`, `/todos`, `/rooted` |
| Links and navigation from an island | [navigation.md](navigation.md) | `/nav`, `/ssr/nav` |
| A LiveView stream is a list prop | [streams.md](streams.md) | `/streams`, `/ssr/streams` |
| HEEx slots inside an island | [slots.md](slots.md) | `/slots`, `/ssr/slots` |
| A form whose controls Solid renders | [forms.md](forms.md) | `/checkout`, `/ssr/checkout` |
| Uploads from an island | [uploads.md](uploads.md) | `/checkout` |
| The installer sets up a fresh application | [installer.md](installer.md) | `mix igniter.install gizzard` |
| The doctor says what is wrong with a setup | [doctor.md](doctor.md) | `mix gizzard.doctor` |
| The generator writes an island | [generator.md](generator.md) | `mix gizzard.gen.island` |
| The example application and the guides' code | [example-application.md](example-application.md) | `examples/demo`, `mix guides`, `mix docs` |

## Baseline preconditions

- Launch with `.agents/skills/verify/scripts/launch.sh`. `doctor.sh` exits 0.
- Never drive an instance that this skill did not start.
- Every page load starts from fresh state. No recipe depends on another.

## Driving conventions

- Browser recipes use `node .agents/skills/verify/scripts/drive.mjs`. Treat each command as literal.
- Select an island by its host id (`#counter`, `#stays`) and server-side buttons by their id (`#inc`).
- Default to Chromium. Repeat a recipe with `--browser firefox` and `--browser webkit` when the change touches the client runtime.
- Mix recipes run in the test environment: `MIX_ENV=test devenv shell -- mix ...`.

## Proof and skip reporting

- Keep the evidence directory that each drive prints, and name it with `--name <feature>`.
- A proof shows the state before the action, the action, and the state after it.
- Report a recipe you could not run with the command you tried and what stopped it. Do not weaken a recipe to make it pass; put the reason in that feature's Gotchas.
