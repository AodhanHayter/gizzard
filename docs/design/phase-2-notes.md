# Phase 2 notes

Phase 2 made the Elixir declaration the source of truth: `use Gizzard`, `attr` and `solid`, encoding of Ecto
and Ash data, the generated `gizzard.gen.ts` with its Mix compiler and tasks, `Gizzard.Info`, `Gizzard.Test`,
and a stable code on every diagnostic ([codes.md](../codes.md)). This file records where the code differs
from [core.md](core.md), what the design left open, what no test covers, and what phase 3 should watch.

## Ash findings on current versions

The findings of experiments E6 and E7 still hold on Ash 3.42.1, ash_phoenix 2.3.27 and Ecto 3.15.0.
`test/gizzard/ash_hazards_test.exs` keeps each one:

- A record read by a normal action carries its private attributes, and `__meta__`, `__metadata__`,
  `calculations` and `aggregates`.
- An unloaded relationship, calculation or aggregate is a truthy `%Ash.NotLoaded{}`.
- A forbidden field is a truthy `%Ash.ForbiddenField{}`.
- Offset and keyset pages keep the query and the actor in `rerun`.
- An `AshPhoenix.Form`'s `data` is the record, private attributes and forbidden fields included, and its
  source holds the actor. live_vue itself was not rerun.

One precision the research did not state: `original_value` holds the real value when an **embedded
resource's own** field policy forbids one of its attributes, and `inspect` hides it. A parent's field policy on
an embedded attribute leaves `original_value` nil.

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 1.5, 2.1 | `gizzard.gen.ts` goes in the nearest `assets/solid/` at or above the declaring file, up to the project root, one file per such directory | No path option is allowed, and this repository's test application keeps its assets under `test/support/` |
| 1.5 | Each interface and the registry carry `// prettier-ignore`, and islands are sorted by name | oxfmt and Prettier would rewrite unions and nested generics, and `--check` would then call the file stale |
| 1.7 | The missing-component warning does not name `mix gizzard.gen.island` | That task is phase 7 |
| 1.7 | A stream, form, upload or JS prop raises `GZ107` when the island renders, not when it compiles | The declaration must compile to get a TypeScript type, and a call site compiles to a plain function call |
| 1.7 | `EncodeError` describes a string by its length, `got: a string of 1 byte`, where the design's example prints `got: "2"`. Numbers, booleans, atoms and `nil` are printed | A token passed where another type was declared would reach the log. The path, the type and the length are enough to find the mistake |
| 2.2 | `solid` defines a bodyless head and then the body with `Kernel.def` | LiveView's `def` puts `%Struct{}` in the head for a required struct attribute, so a wrong value would raise `FunctionClauseError` instead of `EncodeError` |
| 2.2 | `attr` keeps module aliases as compile-time dependencies | The field checks stay current when a schema or resource changes. A declaration module recompiles with them |
| 2.3 | The schema digest covers the island's name and component file and each prop's name, TypeScript type and key | It is what the browser bundle was built from. Docs, defaults, `ssr` and line numbers do not change the bundle. Phase 1's digests changed |
| 3.1 | `phx-target` is not accepted yet. `ssr: false` and `ssr={false}` mark the host `data-ssr="false"` | `phx-target` serves events (phase 3). Phase 5's plug must honour the marker. The test SSR plug ignores it |
| 3.2 | `values:` is also checked at render. On `{:nullable, t}`, `nil` is added to LiveView's values. `default: nil` makes a prop nullable. `id`, `class` and `ssr` cannot be props | A computed value outside `values:` would break the generated union type |
| 4.1 | `Gizzard.Fields` holds which fields a struct type has; `Gizzard.Declaration` does the macros' work | The encoder, the macros and the TypeScript writer share one answer |
| 6 | `%JS{}` and `UploadConfig` are not encoded | Phases 3 and 6 |
| 6 | An Ecto column is `T \| null` unless it is a primary key, and `belongs_to`, `has_one` and `embeds_one` are nullable. A plain struct's fields are `unknown`, and a nested list on one sends the named keys | Ecto does not record `NOT NULL`, and a plain struct has no types. Declare a shape where a column cannot be null |
| 6.1 | Types come from public introspection functions, not `Ash.Info.Manifest` | Cheap lookups with no generation step, which the digest needs on each render |
| 6.1 | With field policies, every field but a primary key is nullable. A single relationship is always nullable, and so is an aggregate other than `count`, `exists` and `list` that has no default | A policy can forbid a field or filter the related record out |
| 6.1 | A nullable field of an Ash typed map that is absent is sent as `null` | Ash leaves unset keys out of the map |
| 7.2 | A running island whose digest differs stops applying updates, and resumes if the server sends its digest again | New values must not reach a component built for other declarations |
| 9.3 | A code starts each message. `CompileError` has no code field; the Mix compiler's diagnostics carry `details.code` | `mix gizzard.doctor --format json` is phase 7 |
| 9.4, 9.6 | `Info` lists attributes only. `island/2` matches a DOM id first, then a name. No `emit/3`, `slot_html/2` or rows | Events, slots and streams are later phases |
| 2.1 | The compiler runs after `:elixir` whether it is listed before or after it | LiveView's compiler is listed first, Gizzard's usually last |

The test application changed too. Its stale-bundle case rewrites the digest in the browser instead of using a
hand-written host, and `mix test.all` runs `npm ci` before `mix test`, which type-checks generated files.

## Where the design was wrong or underspecified

- **Ecto nullability (6).** The design reads types from Ecto, which cannot say whether a column may be null.
- **Missing keys (6).** "A missing key raises" does not fit an Ash typed map, which omits unset keys.
- **Forbidden fields under a shape (6.1).** A shape applied to a resource with field policies may declare a
  field non-null. A forbidden value is still sent as `null`, so TypeScript's type is wrong there. Declare such a
  field `{:nullable, t}`, or name it in a `{Resource, fields}` type, which is nullable already.
- **Keyset cursors (6.1).** `before` and `after` are sent as the design says. They hold sort values, unsigned
  unless `keyset_signing_secret` is set. A page sorted by a private attribute puts that value in the cursor.
- **`values:` (3.2).** The design does not say whether it is checked at render.
- **Code reloading (2.1).** "Written by `mix compile` in dev" is not enough for a running server. Phoenix's
  default `reloadable_compilers` leaves `:gizzard` out. The application must add it, which the README says and
  the installer of phase 7 should do. Checked once by hand with Phoenix 1.8.19 in the fixture project: the file
  was rewritten with `:gizzard` listed and not without it.
- **Declarations compiled with the library.** `Code.ensure_loaded?/1` does not wait for the parallel compiler,
  so an Ash resource could be taken for a plain struct when this repository recompiled. `Gizzard.Fields` uses
  `Code.ensure_compiled/1`.

## Lint exceptions

No new suppressions and no rule changes. Phase 1's one line in `assets/registry.ts` stays. `.formatter.exs`
imports Ash's formatter rules and exports `solid` without parentheses.

## Not covered by a test

- The Phoenix code reloader (see above).
- In a browser: `GZ407`, which only the development build logs, `GZ408`, `GZ409`, and `GZ401` for a slow
  chunk. Their texts are tested.
- `{:async, t}` in a browser, and the TypeScript types of streams, forms, uploads and JS against real values:
  nothing renders them yet, so their shapes are provisional.
- Recompilation after a change of an Ecto schema or an Ash resource. It is tested with a plain struct.
- Umbrella projects and releases.
- Safari itself and mobile browsers. The WebKit run uses Playwright's build.

## Open risks for phase 3

- **Events are part of the contract.** `on_<event>` attributes must join the schema digest and the names that a
  prop may not take.
- **`push_<island>` guards** must cover the internal types `{:values, ..}`, `{:union, ..}` and `{:optional, ..}`,
  not only the ones a declaration writes. `to_plain!/3` already applies every rule to a payload.
- **`phx-target`** and `data-target` are not emitted.
- **`%JS{}`** operations must pass through the walker when JS props are encoded.
- **Encoding cost.** `{Module, fields}` looks its fields up for each row. Measured on an Apple M4 Max, one
  scheduler, median of 41 runs, per 1,000 rows of four fields: 3.3 ms for an Ecto schema against 1.7 ms for an
  equal shape, 6.8 ms for an Ash resource against 4.5 ms, and 10.8 ms for a bare resource of seven attributes.
  The likely cost is the reflection, which was not profiled. Resolving a type once per list would remove most of
  it.
- **A file left behind.** Deleting the last island leaves its `gizzard.gen.ts`, since nothing then says where it
  was.
