# Phase 1 notes

Phase 1 built the skeleton of [core.md](core.md): `Gizzard.Wire`, the host markup, the client runtime, the
`gizzard/vite` plugin and a browser suite in Chromium, Firefox and WebKit. This file records where the code
differs from the design, what the design left open, what no test covers, and what phase 2 should watch.

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 1.7 | The `EncodeError` hint suggests a shape, `%{id: :integer, name: :string}`, not `{MyApp.Accounts.User, [:id, :name]}` | `{Mod, fields}` is phase 2. A hint must paste and work today |
| 1.7, 9.3 | `EncodeError` carries no `GZ301` code | 9.3 asks for stable codes, and the message text in 1.7 has none. The text follows 1.7 |
| 3.2 | The encoder does not check `values:`, and `{:map, t}` and plain maps also take integer keys, sent as strings | `values:` belongs to the declaration macros. `JSON` in Elixir takes integer keys |
| 3.4 | `gizzard()` builds the server bundle from `solid/gizzard.gen.ts` under the Vite root and writes `../priv/ssr/server.mjs`. Vite's `environments.ssr.build` overrides both | The plugin has no options, and the design does not say where the entry and output are |
| 3.4 | The server's `render(batch)` takes no options: no Vite manifest and no nonce. The plugin does not serve dev SSR | Both belong to phase 5. Until then a `lazy` component fails on the server |
| 5.1 | No `data-target`, `data-e-*`, `data-j-*` or `data-s-*` | They serve events and slots, which are later phases |
| 5.1 | The runtime adds and removes only the class names that came from the server, and does not overwrite `class` | An overwrite would drop classes that LiveView adds to the element |
| 7.2 | The hook, the connection state and the runtime are kept per host in a `WeakMap`, not as fields that the runtime owns | See "Hooks can mount first" below |
| 7.2 | The runtime holds LiveView's hook but nothing uses it yet | Phase 3 pushes through it |

The toolchain also differs from what the brief sketched:

- `npm run fmt` and `npm run fmt:check` name the TypeScript and JavaScript files. A bare `oxfmt --check` also
  checks the Markdown under `docs/`, which fails and which the git hooks do not check.
- There is no separate `typecheck` script. `npm run lint` type-checks with the single `tsconfig.json`.
  `tsconfig.build.json` only emits the package.
- `.npmrc` sets `install-links=true`. Without it npm installs the development dependencies of the two linked
  Phoenix packages, about 1,300 packages.
- `priv/static/` is not committed. A Git dependency on Gizzard would have no JavaScript. A release must run
  `npm run build` before it publishes.
- `.formatter.exs` imports Phoenix's formatter rules and the HEEx formatter.
- Node is not part of `devenv.nix`. Node 24 or later must be on `PATH`.

## Where the design was wrong or underspecified

- **Hooks can mount first (7.1, 7.2).** A client-rendered island starts in a microtask, after LiveView has
  called the hook's `mounted()`. The listing in 7.2 assumes that the runtime exists when the hook runs. A hook
  that stored itself on the runtime would be lost, and `connected()` would stay false.
- **Optional props (3.2, 6).** The design says that an attribute with neither `required` nor `default` is
  `T | null`, and that the encoder rejects `nil` for a required type. The declaration must therefore wrap the
  type in `{:nullable, t}`. Phase 2's macro has to do that.
- **Spreads (5.2).** "A spread resends every prop" holds for a computed spread, such as `{@props}` or
  `{Map.new(...)}`. LiveView 1.2.18 splits a literal map, `{%{"data-p-a" => ..., "data-p-b" => ...}}`, into one
  part per key.
- **Ash shapes (6).** The design checks a shape applied to an Ash resource against its public fields. Phase 1
  has no Ash support, so a shape can name a private attribute. Do not use one on an Ash resource before
  phase 2.
- **Server HTML of an async island (8).** Its HTML holds an inline `<script>` that registers the pending value
  with `_$HY`. A Content-Security-Policy needs the nonce on it, so phase 5 must give `renderToString` the
  nonce. A plug that drops the hydration script but keeps the island HTML makes that script throw.

## Not covered by a test

- A chunk that fails to load or takes over 5 seconds, and the late island that then renders over its server
  HTML.
- Moving an island's element without removing it (the microtask check of 7.4).
- Live navigation, nested and sticky LiveViews, islands in the root or app layout, pages without a LiveView,
  and islands inside `<.portal>`.
- An unknown island name, a `data-p-*` attribute that is not JSON, `useLive()` outside an island and
  `useLive().el`.
- The development bundle. The suite runs the production bundle. It was run once by hand against a development
  build: every test passed except isolation, which expects the empty island of production. The development
  error box and the warning for rows without a key were also seen once by hand.
- Safari itself and mobile browsers. The WebKit run uses Playwright's build.
- Large lists and compressed sockets.

## Open risks for phase 2

- **One interpolation per prop.** The generated template must not build the `data-p-*` attributes from a list.
  The browser suite guards only the hand-written counter host.
- **Prop names.** Nothing rejects a name with capitals yet. The browser would send `firstName` to the
  component as `firstname`.
- **The schema digest** covers the island's name and each prop's name, type and `key`. Events, pushes and slots
  must join it when they arrive.
- **The schema is checked when an island starts.** A rejoin onto a newer server updates `data-schema` on a
  running island, and `sync()` then applies the new values to the old component.
- **Server errors** reach the log as `String(error)`, without the stack that section 8 asks for.
- **The test SSR plug** (`test/support/ssr_plug.ex`) is test code. It has no pool, time budget or failure
  policy, and it assumes that no `<solid-island` text appears outside a real element. Do not promote it to
  `Gizzard.SSR`.

## Lint exceptions

Configuration: no rule is turned off or changed beyond what `js-lint` shipped. `tmp/**`, which holds the built
test application, is in the ignore lists of `oxlint.config.ts` and `.oxfmtrc.json`.

Line suppressions, one:

| File | Rule | Reason |
|---|---|---|
| `assets/registry.ts`, `loadIsland` | `typescript/no-unsafe-type-assertion` | A registry holds components with different props. The server's declaration says which props each one gets and the schema digest checks that, which TypeScript cannot see |

How the two anti-slop rules shaped the code:

- `anti-slop/no-runtime-typeof`: `parseProp` checks every parsed value with a recursive type guard, although
  `JSON.parse` can only produce JSON. Each changed prop is walked once more than it needs to be. This is the
  one shape that the rule forced and that a reader would not choose.
- `anti-slop/no-unknown-parameters`: a function that receives an error names it `cause`. Promise chains are
  written as `async` functions with `try`, because `unicorn/catch-error-name` wants a `.catch` parameter named
  `error`, `typescript/use-unknown-in-catch-callback-variable` wants it typed `unknown`, and this rule allows
  `unknown` only under the name `cause`.
