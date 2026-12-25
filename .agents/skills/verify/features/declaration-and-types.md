# The declaration drives the component, the types and the tools

A developer declares an island once, in Elixir, with `attr` lines and `solid :name` in a `use Gizzard` module. That gives a function component with LiveView's compile-time checks, a generated `gizzard.gen.ts` that each `.tsx` is type-checked against, and a list of islands for people and agents.

## Sub-features

- `declare-component` makes `<.name />` a function component with checked attributes.
- `declare-list` lists every declared island with its props, file and location.
- `declare-types` writes `gizzard.gen.ts` and reports when it is stale.
- `declare-tsc` fails the type check when a `.tsx` disagrees with its declaration.
- `declare-diagnostics` gives each mistake a message that says what to write, with a stable `GZ` code listed in `docs/codes.md`.

## How to get to it (user POV)

- The test application's declarations are in `test/support/islands.ex`, and its generated file is `test/support/assets/solid/gizzard.gen.ts`.
- Run the Mix tasks in the test environment, where those declarations are compiled.

## Driving it with mix

Preconditions: none. These need no server.

- **List.** Run `MIX_ENV=test devenv shell -- mix gizzard.list`. It prints one block per island: the tag, the declaring module with file and line, the `.tsx` path and each prop with its type. `MIX_ENV=test devenv shell -- mix gizzard.list --json` prints the same as JSON; pipe it through `jq 'length'` to count them.
- **Types are current.** Run `MIX_ENV=test devenv shell -- mix gizzard.types --check`. Exit code 0 and no diff.
- **Types go stale.** In `test/support/islands.ex`, change one prop's type (for example the first `attr :count, :integer` to `:string`), then run the `--check` command again. It exits non-zero and prints the diff. Revert with `git checkout test/support/islands.ex`, run it once more, and confirm exit code 0.
- **The type check catches a mismatch.** Run `devenv shell -- mix test test/gizzard/tsc_test.exs`. It type-checks a `.tsx` whose props disagree with the declaration and expects a failure that names the prop. Changing a type by hand does not always fail the check: a component that only prints a prop accepts a `string` where it had a `number`.
- **Messages.** `devenv shell -- mix test test/gizzard/diagnostics_test.exs` compares each compiler message with its stored text.

## Gotchas

- Without `MIX_ENV=test`, the Mix tasks see no islands, because the library itself declares none.
- `mix compile.gizzard` writes `gizzard.gen.ts` only in the dev environment. Elsewhere it warns that the file is stale. Use `mix gizzard.types` to write it on demand.
- A Phoenix application must list `:gizzard` in `reloadable_compilers`, or the code reloader skips the generator.
- Always revert a deliberate edit to a declaration before you finish. `git status --short` must be clean of them.
- `event`, `push`, slots, streams, forms and uploads can be declared as types but raise at compile time when an island uses one. They belong to later phases.
