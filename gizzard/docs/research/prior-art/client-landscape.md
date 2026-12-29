# Client landscape: SolidJS, the LiveView client, build tooling, SSR runtimes, other bridges

Checked on 2026-12-23 against the npm registry, hex.pm, GitHub and pinned source.

## 0. How to read this report

### Evidence labels

- A citation follows each factual claim. Prefixes such as `solid:` resolve through the table below.
- **RUN** means I executed it against the published npm package. Section 9 gives the method and output.
- **INFERRED** means I reasoned it from cited source and did not run it.
- **UNVERIFIED** means I could not check it.
- A bare file name, such as `view.ts:641`, refers to the last full path with that name in the same section.

### Pins

| Prefix | Repository | Pin | Link base |
| --- | --- | --- | --- |
| `solid:` | solidjs/solid, `solid-js@2.0.6` | `f61fcd272b46533530c76d9db920ddfad2047a42` | `https://github.com/solidjs/solid/blob/<pin>/` |
| `svp:` | solidjs/solid-vite-plugin, 3.0.1 | `cbc6ce29085b667730b75cbfa6ded79be44d357e` | `https://github.com/solidjs/solid-vite-plugin/blob/<pin>/` |
| `lv:` | phoenixframework/phoenix_live_view, v1.2.18 | `27cc8be10e7ae89732f61fc6ce948bf9a2be68b1` | `https://github.com/phoenixframework/phoenix_live_view/blob/<pin>/` |
| `phx:` | phoenixframework/phoenix, v1.8.19 | `5cf7b8ec0c136204e287a5df77ca2878f9a8556b` | `https://github.com/phoenixframework/phoenix/blob/<pin>/` |
| `volt:` | elixir-volt/volt, 0.24.0 | `d4a0990f72dd92d6033baebd9b7a05d76e4490b7` | `https://github.com/elixir-volt/volt/blob/<pin>/` |
| `qb:` | elixir-volt/quickbeam, 0.11.3 | `d216021a77eae877e5f5077fe59637e12397b4eb` | `https://github.com/elixir-volt/quickbeam/blob/<pin>/` |
| `vapor:` | elixir-volt/phoenix_vapor, 0.6.1 | `7897e38e6fd110803e3bd51cdb7e7e349ec0d0c6` | `https://github.com/elixir-volt/phoenix_vapor/blob/<pin>/` |
| `njs:` | revelrylabs/elixir-nodejs, 3.2.0 | `ecee74fc2bd312eeb51e1f2b042f6f2b6a44d206` | `https://github.com/revelrylabs/elixir-nodejs/blob/<pin>/` |
| `deno:` | aglundahl/deno_rider, 0.2.1 | `97318d9a373097b0ee19305e649673c6143030f0` | `https://github.com/aglundahl/deno_rider/blob/<pin>/` |
| `pvite:` | LostKobrakai/phoenix_vite, 0.6.1 | `abaf62e74a17a7501c99161646ea20a337007b25` | `https://github.com/LostKobrakai/phoenix_vite/blob/<pin>/` |
| `bunex:` | crbelaus/bun, 2.0.1 | `a3642418f9ed2b070117c49f352b03a8fe806a99` | `https://github.com/crbelaus/bun/blob/<pin>/` |
| `inertia:` | inertiajs/inertia-phoenix, 3.4.0 | `ebcb495d2fb4b9266bdc9c0c3f843fbdde736953` | `https://github.com/inertiajs/inertia-phoenix/blob/<pin>/` |
| `astro:` | withastro/astro | `0101b4b7a77f747cfa61b72d4dcbe4b5ec2fd74d` | `https://github.com/withastro/astro/blob/<pin>/` |
| `lstate:` | launchscout/live_state, 0.9.0 | `7a406ba633ab1e9f4bdfaa9f43e663cef7997a37` | `https://github.com/launchscout/live_state/blob/<pin>/` |
| `live_solidjs/` | local clone | `28643db64c241de335391ef3fe460a19a913f7f3` | local |
| `live_vue/` | local clone | `b37993588bdf301982ec9ff68023e4b9e24f5e99` | local |
| `live_react/` | local clone | `32b2bf3b711caf5d0e7601dd1de748c1e6f7310b` | local |
| `live_svelte/` | local clone | `767b2d7c728c8ebd4eb870a233aa0cb0d16ad895` | local |

### The short version

1. **Solid 2.0 is stable.** `latest` is 2.0.6. `live_solidjs` targets Solid 1.9. A new library should target 2.x.
2. **All Solid roots on a page share one scheduler.** One uncaught error stops every island. One island's async read can delay another island's update. Gizzard must isolate islands itself.
3. **Solid does not support late hydration.** The maintainers call this intentional. LiveView hooks mount late, after the socket join, so the obvious design is the fragile one.
4. **`reconcile` with a key is enough for correctness.** Patches save server work and wire bytes, not DOM work.
5. **`mix phx.new` still ships the esbuild CLI, which cannot load plugins.** It cannot compile Solid JSX without help.

---

## 1. SolidJS today

### 1.1 Versions

Source: `https://registry.npmjs.org/<package>`.

| Package | `latest` | Other tags | Notes |
| --- | --- | --- | --- |
| `solid-js` | **2.0.6** (2026-12-20) | `v1-latest` 1.9.21, `next` 2.0.0-rc.23 | 2.0.0 shipped 2026-11-17 ([release](https://github.com/solidjs/solid/releases/tag/solid-js%402.0.0)) |
| `@solidjs/web` | 2.0.6 | `next` 2.0.0-rc.23 | New home of the DOM and SSR runtime |
| `@solidjs/signals` | 2.0.6 | | Reactive core and stores |
| `@solidjs/compiler` | 2.0.5 | | Native Rust JSX compiler |
| `@solidjs/babel-plugin` | 2.0.5 ([release](https://github.com/solidjs/solid/releases/tag/%40solidjs%2Fbabel-plugin%402.0.5)) | | Babel fallback |
| `@solidjs/vite-plugin` | **3.0.1** (2026-11-17) | | Replaces `vite-plugin-solid` |
| `vite-plugin-solid` | 2.11.17 | `next` 3.0.0-next.27 | **Solid 1.x only.** Peer `solid-js ^1.7.2` |
| `@solidjs/element` | 2.0.2 | | Replaces `solid-element` |
| `solid-element` | 1.9.2 | | Solid 1.x only. Peer `solid-js ^1.9.14` |
| `solid-refresh` | 0.7.8 | `next` 0.8.0-next.7 | No longer used by the Solid 2 plugin (`svp:README.md:1373-1377`) |
| `babel-preset-solid` | 1.9.19 | `next` 2.0.0-rc.2 | No stable 2.x under this name |
| `@solidjs/start` | 2.2.5 | `v1-latest` 1.5.1 | Peer `solid-js ^1.9.15`, so **still Solid 1.x** |
| `unplugin-solid` | 3.0.0 | | Solid 2, includes an esbuild adapter |
| `esbuild-plugin-solid` | 0.6.0 (2024-05-05) | | Solid 1 era, uses Babel |

> **Trap.** `npm i solid-js vite-plugin-solid` now installs a mismatched pair: Solid 2 with a Solid 1 plugin. An installer must use the new names.

Solid 1.x continues on a `1.x` branch and the `v1-latest` tag ([release notes](https://github.com/solidjs/solid/releases/tag/solid-js%402.0.0)).

### 1.2 Breaking changes that affect an integration library

| Area | Solid 1.x | Solid 2.0 | Effect on Gizzard | Source |
| --- | --- | --- | --- | --- |
| Imports | `solid-js/web`, `solid-js/store` | `@solidjs/web`, `solid-js` | Two runtime packages to resolve and dedupe | `solid:documentation/solid-2.0/MIGRATION.md:22-40` |
| JSX types | `jsxImportSource: "solid-js"` | `"@solidjs/web"` | The installer writes `tsconfig.json` | `MIGRATION.md:66-79` |
| Reads after writes | Immediate | Old value until microtask or `flush()` | Tests and hooks need `flush()` | `MIGRATION.md:101-115` |
| Effects | `createEffect(fn)` | `createEffect(compute, apply)` | All composables change shape | `MIGRATION.md:117-137` |
| Mount | `onMount` | `onSettled`, may return cleanup | | `MIGRATION.md:186-201` |
| Nested `createRoot` | Outlives its parent | **Owned by its parent** | Makes a shared parent owner practical | `MIGRATION.md:203-221` |
| Store writes | Path arguments, `produce` | Draft callback only | Patch code is rewritten | `MIGRATION.md:404-416`, `942-961` |
| Raw values | `unwrap` | `snapshot` | Use before `pushEvent` | `MIGRATION.md:418-423` |
| Async | `createResource`, `createAsync` | Any computation can return a Promise | No separate async primitive | `MIGRATION.md:324-351` |
| Boundaries | `Suspense`, `ErrorBoundary` | `Loading`, `Errored` | | `MIGRATION.md:310-322`, `904-920` |
| Transitions | `startTransition` | Built in: `action`, `isPending` | | `solid:packages/solid/skills/solid-2.0/SKILL.md` |
| Context | `<Ctx.Provider>` | `<Ctx value>`; throws if missing | | `MIGRATION.md:714-748` |
| Events | Document-level delegation | **Delegated per render root** | Islands no longer cross-fire | `MIGRATION.md:611-618` |
| Lowercase `onclick` | Bound an event | Sets an attribute | Common agent mistake | `MIGRATION.md:592-601` |

`createAsync` is exported by the 1.x `@solidjs/router` ([1.0.3 types](https://unpkg.com/@solidjs/router@1.0.3/dist/data/index.d.ts)), not by `solid-js`. In 2.0 the documented form is `createMemo(() => fetchUser(id()))` under `<Loading>` (`MIGRATION.md:326-340`).

### 1.3 What 2.0 adds that suits LiveView

- **Optimistic state with rollback:** `createOptimisticStore` and `action` (`MIGRATION.md:380-402`).
- **`until(predicate)`** holds an action open until confirmed data arrives. The docs name live sockets as a use (`MIGRATION.md:764`).
- **`from(subscribe)`** turns a callback source into an async iterable (`solid:packages/signals/src/from.ts:128-155`). It fits `handleEvent`.
- **`onHead`** on `renderToString` hands head content to a host that owns the document (`solid:packages/web/src/server.ts:1791-1802`).
- **Agent tooling:** coded diagnostics, bundled skills in `node_modules/solid-js/skills/`, and a dev endpoint at `/__solid/diagnostics` (`svp:README.md:143-159`).

### 1.4 SolidStart

Not relevant as a dependency. Phoenix already owns routing, sessions and the document. Its `latest` still needs Solid 1.x. For Solid 2, "start mode" in the Vite plugin takes its place (`svp:README.md:233-236`). Gizzard should leave `start` off and use only the transforms.

### 1.5 Custom elements

`@solidjs/element` walks up the DOM to find a parent owner, including through slots (`solid:packages/element/src/index.ts:30-40`), then runs inside that owner (lines 68-70). It warns when the owner came from a second copy of Solid (lines 71-88). Both ideas transfer to nested islands.

---

## 2. Solid primitives an integration should build on

### 2.1 Props: one store per island

**Pattern.** Hold server props in one `createStore`. Pass the store proxy as `props`. Update it through the setter.

```tsx
const [props, setProps] = createStore(initialProps);
const dispose = render(() => createComponent(Component, props), el);
// later, in the hook's updated()
setProps(draft => { reconcile(nextProps, key)(draft); });
flush();
```

Why a store and not signals:

- Component props are read as `props.x`, and the property read is what tracks (`solid:packages/solid/CHEATSHEET.md:206-226`). A store proxy already behaves that way.
- One signal per prop replaces whole values, so a changed list loses row identity. `@solidjs/element` uses this simpler model (`solid:packages/element/src/index.ts:14-28`).
- Astro's shipping Solid 2 renderer uses a store plus `reconcile` (`astro:packages/renderers/solid-js/src/client.ts:61-76`).

`shallow: true` is a performance opt-in for data whose records change wholesale (`solid:documentation/solid-2.0/04-stores.md:174-207`). Offer it per prop later, not by default.

**Warning on identity.** Do not hand the store an object and then mutate it. The store sees the same reference and skips it (`04-stores.md:172`). Parse a fresh object per update.

### 2.2 `reconcile` and drafts

- `reconcile(value, key)` now runs *inside* the setter, on a draft (`04-stores.md:154-168`).
- The default key is `"id"`. `null` means positional (`solid:packages/signals/src/store/index.ts:174-187`).
- Rows without the key field are merged by position. The code computes `nk` as `undefined` and skips the keyed branch (`solid:packages/signals/src/store/store.ts:1953-1957`).
- **RUN:** prepending to rows keyed by `uuid` while reconciling on `"id"` made the first row's proxy take the new row's data. Local state then sits on the wrong row, with no warning.
- **RUN:** reconciling the props root throws `Cannot reconcile states with different identity` if a prop named `id` changes. The check is at `store.ts:1906-1913`.

The last item is a real trap: `<.solid id={@user.id}>` style props hit it. **Reconcile each top-level prop separately, never the root.**

`produce` is gone because drafts are the default (`MIGRATION.md:942-961`).

### 2.3 Roots, disposal and ownership

- `render(code, el, init, { renderId, onError })` returns a disposer. It flushes before returning, so first paint is synchronous (`solid:packages/web/src/client.ts:376-457`).
- The disposer stops effects **and** sets `element.textContent = ""` (`client.ts:452-456`).
- `hydrate` documents that DOM nodes are "left in place" on dispose (`client.ts:2551-2552`). The code returns `render`'s disposer, which clears them (`client.ts:2604`, `2787`). **Docs and code disagree.**
- The options type lists `owner` (`client.ts:395`, `2569`), but no code in that file reads `options.owner`. Do not rely on it.

**Pattern.** Dispose synchronously in `destroyed()`. All four prior libraries wait for `phx:page-loading-stop` instead (`live_solidjs/assets/js/live_solidjs/hooks.tsx:163-170`, `live_vue/assets/hooks.ts:93`, `live_react/assets/js/live_react/hooks.js:129`, `live_svelte/assets/js/live_svelte/hooks.svelte.js:157`). That event does not fire for in-place removals, so timers and effects leak ([live_vue #142](https://github.com/Valian/live_vue/issues/142)).

### 2.4 Islands are not isolated from each other

This is the most important runtime finding. All roots share one scheduler.

**Errors.** An error that no boundary catches halts the whole reactive system, permanently (`solid:packages/signals/src/core/scheduler.ts:949-1002`). `schedule()` then returns early (lines 937-941).

- **RUN:** three separate roots. An error in guarded root G left B working. An error in unguarded root A stopped B from ever updating again.
- In development, a new `render()` clears the halt. In production it stays a "hard crash" (`client.ts:414-418`).

**Async.** Writes made in the same synchronous frame land together. If one starts async work, the rest wait (`SKILL.md`, "Also" list).

- **RUN:** island A's update started a 60 ms async memo. Island B's plain update, written in the same tick, was held for the same 60 ms.
- **RUN:** calling `flush()` between the two updates let B update at once.

LiveView calls every `updated()` hook in one loop (`lv:assets/js/phoenix_live_view/dom_patch.ts:589-590`), so this happens on any patch that touches two islands.

**Pattern.** Gizzard must always:

1. Wrap each island in `<Errored>` and pass `onError` to `render`.
2. Wrap each island in `<Loading>`, with a matching boundary on the server.
3. Call `flush()` after each island's props update.
4. Ensure a single copy of `solid-js` (`CHEATSHEET.md:616`).

### 2.5 Context across separate roots

Context follows the owner tree. `createOwner` copies `parent._context` (`solid:packages/signals/src/core/owner.ts:446-513`). Two independent roots share nothing.

| Option | How | Good for | Cost |
| --- | --- | --- | --- |
| **Shared parent owner** | One page-level `createRoot`. Mount each island with `runWithOwner(pageOwner, () => render(...))` | Context for all islands: theme, socket state, i18n | Must dispose islands individually |
| Nearest owner lookup | Stamp the owner on the element and walk up, as `@solidjs/element` does | Nested islands and slots | Needs parent mounted first |
| Module store | Export a store from a module | Simple client state | Shared across requests during SSR (`CHEATSHEET.md:393-401`) |
| One root plus Portals | A single app renders each island into its element with `<Portal mount>` | Full tree, single devtools view | **No SSR.** The server renders nothing for a Portal (`solid:packages/web/src/index.server.ts:143-159`) |

**Recommended:** the shared parent owner. **RUN:** a root created under a parent owner is disposed with that parent. Passing context through `render()` this way is **INFERRED** from `owner.ts:469`.

`CHEATSHEET.md:591` says "`Portal` throws on the server". The source says it renders nothing and explains why throwing was removed. The source is right.

### 2.6 Server rendering functions

| Function | Async data | Output | Use |
| --- | --- | --- | --- |
| `renderToString` | Throws when serializing an async value (`server.ts:1846-1859`) | String | Default for props-only islands |
| `await renderToStream(...)` | Waits for every boundary (`server.ts:2048-2066`) | Full string | Islands with `lazy` or async reads |
| `renderToStream(...).pipe` / `.readable` | Streams | Chunks | Not usable inside a HEEx render (**INFERRED**: the dead render needs a complete value) |

`renderToStringAsync` was removed. Awaiting `renderToStream` is "the replacement for the removed renderToStringAsync" (`solid:packages/web/src/server.ts:3757-3759`).

**Pattern.** Call `renderToString` first. Use the awaited stream when a component opts into async. Always pass `renderId`, a `manifest` if `lazy` is used (`solid:packages/solid/src/server/component.ts:344-346`), and `onHead`.

### 2.7 Hydration with several islands

How it works:

- The server writes `_hk` attributes, prefixed by `renderId` (`server.ts:5715-5718`, `1905`).
- `hydrate` collects nodes whose `_hk` starts with that id (`client.ts:3622-3639`).
- Island integrations are an expected shape: "one render per island into the same document" (`client.ts:2692-2700`).
- `window._$HY` must exist first. `generateHydrationScript()` creates it (`server.ts:6058-6073`). Put it once in the root layout. `hydrate` reads `hy.s` without a guard (`client.ts:2575-2588`), so a missing script throws.

**The late-hydration problem:**

- When a hydration pass ends, Solid sets `_$HY.done = true` in a `setTimeout` (`solid:packages/solid/src/client/hydration.ts:446-463`).
- After that, `hydrate()` does a plain client render (`client.ts:2605`). Server nodes are replaced, with no warning.
- Maintainers closed a report of this as intentional: "Later roots should hydrate eagerly at load" ([solid #3845](https://github.com/solidjs/solid/issues/3845)).
- Astro hit it in production ([astro #18920](https://github.com/withastro/astro/issues/18920)). Its fix queues islands and resets `_$HY.done = false` before each (`astro:packages/renderers/solid-js/src/client.ts:7-29`, `96-103`).
- Solid 1.9.21 has the same check ([web.js:354](https://unpkg.com/solid-js@1.9.21/web/dist/web.js)).

**The LiveView twist.** Hooks mount after the socket join, once the connected render has patched the page (`lv:assets/js/phoenix_live_view/view.ts:641-646`). By then `data-*` attributes hold connected-render values, while the HTML came from the dead render. `live_react` lost hydration entirely this way ([live_react #57](https://github.com/mrdotb/live_react/issues/57)).

**Recommended design (INFERRED, prototype first):**

1. In `app.js`, before `liveSocket.connect()`, find every server-rendered island.
2. Read its dead-render props from `data-*`.
3. Call `hydrate(fn, el, { renderId })` for all of them in one synchronous pass.
4. In the hook's `mounted()`, adopt the existing root and reconcile connected props into its store.
5. For islands added by a later patch, use `render()`. Do not server-render them.

A simpler fallback is to hydrate in `mounted()`. One view's hooks mount in one synchronous loop (`view.ts:612-618`), so they share a hydration pass. Nested LiveViews join later and would miss it, and props may no longer match the HTML.

The early design also makes islands interactive before the socket connects. The inner element needs `phx-update="ignore"` so the join patch leaves the children alone (`dom_patch.ts:392-403`).

### 2.8 `lazy`, `Loading`, errors, transitions

| Primitive | Correct pattern | Source |
| --- | --- | --- |
| `lazy(() => import(...))` | Use for the component registry. Preload chunks for islands on the page. The server needs a manifest | `solid:packages/solid/src/client/component.ts:106-142` |
| `clientOnly(() => import(...))` | Map an `ssr={false}` island to this when it needs a fallback in the HTML | `solid:packages/web/src/index.ts:431-465` |
| `<Loading on={...}>` | One per island, same position on server and client | `MIGRATION.md:765` |
| `<Errored>` | One per island. `fallback` receives an accessor and `reset` | `CHEATSHEET.md:352-356` |
| Transitions | No `startTransition`. Use `action` around `pushEvent` | `MIGRATION.md:380-402` |

`await import()` before `hydrate()` risks missing the hydration window in 2.7. Load modules for on-page islands first, then hydrate together.

---

## 3. Mapping JSON Patch onto Solid stores

### 3.1 What I measured

Setup: a five-row list. Each row has two leaf effects. **RUN** on `@solidjs/signals@2.0.6`, development build.

| Update | Rows re-created | Leaf effects run | List effect run |
| --- | --- | --- | --- |
| `reconcile` full props, nothing changed | 0 | 0 | 0 |
| `reconcile` full props, one leaf changed | 0 | 1 | 0 |
| Patch: `d.items[2].name = "X"` | 0 | 1 | 0 |
| Patch: replace a row object, same `id` | **1** | 2 | 1 |
| Patch: `reconcile(row, "id")(d.items[2])` | 0 | 1 | 0 |
| `reconcile` full props, insert at head | 1 | 2 | 1 |
| Same, positional (`key: null`) | 1 | **7** | 1 |
| Patch: `splice(0, 0, row)` | 1 | 2 | 1 |
| Patch: `splice(1, 1)` | 0 | 0 | 1 |
| Assign a fresh, equal array to the key | **5** | **10** | 1 |

### 3.2 Reading the result

**`reconcile` is enough for DOM work.** With the right key it matches hand-written patches. Unchanged values never reach a write: the object loop checks `pv !== nv` first (`store.ts:2018-2036`).

**Where the costs differ:**

| Cost | Full object + `reconcile` | JSON Patch |
| --- | --- | --- |
| Server diff | None | Must keep and compare old props |
| Wire size | All props | Only changes |
| Client parse | All props | Only changes |
| Client walk | Every key of every wrapped object | Only patched paths |
| DOM updates | Minimal with the right key | Minimal if objects are reconciled |
| Lost update | Next update repairs it | Client is wrong until resync |

`reconcile` does prune. It skips a subtree that nothing has read (`store.ts:1873-1879`) and stops at identical references (line 1948). JSON decoding makes new references, so that second shortcut rarely helps here.

**The naive approach is the expensive one.** Assigning a fresh array re-creates every row. `live_solidjs` does this for each non-stream prop: `this._setProps(key, newProps[key])` (`live_solidjs/assets/js/live_solidjs/hooks.tsx:145-150`). **RUN** on Solid 1.9.21 stores: that call re-created 5 of 5 rows. Wrapping the value in `reconcile` re-created 0.

### 3.3 Mapping RFC 6902 operations

| Operation | Draft code |
| --- | --- |
| `replace` a scalar | `parent[key] = value` |
| `replace` an object or array | `reconcile(value, rowKey)(parent[key])` when both sides have the same type, else assign |
| `add` to an object | `parent[key] = value` |
| `add` to an array | `parent.splice(index, 0, value)`; `-` means `push` |
| `remove` | `delete parent[key]` or `parent.splice(index, 1)` |
| `move` in an array | `const [x] = a.splice(from, 1); a.splice(to, 0, x)` |
| `copy` | Assign `snapshot(value)` |
| `test` | Not needed on a trusted, ordered channel |

- **RUN:** `move` through two splices keeps row identity. No row was re-created.
- Solid ships `storePath`, a 1.x compatibility helper (`solid:packages/signals/src/store/storePath.ts:197-232`). It fits badly: it merges objects rather than replacing them (lines 90-102). A small loop over drafts is simpler.
- Block `__proto__`, `constructor` and `prototype` in paths. `storePath` does the same (lines 38-40).

### 3.4 Recommendation

1. **Start with changed top-level props only.** LiveView already tracks which assigns changed. Send those props whole and `reconcile` each one.
2. **Use positional operations for streams.** The server has no old copy to diff.
3. **Add JSON Patch as an optimisation** for large props, using the same store.
4. **Send full props on mount and reconnect.** `live_react` documents why a diff is unsafe there (`live_react/assets/js/live_react/hooks.js:113-124`).
5. **Make the row key explicit**, with `id` as the default. Warn in development when a list of objects lacks it.

---

## 4. The LiveView JavaScript client today

Current version: **1.2.18** (2026-12-15), on both [hex](https://hex.pm/packages/phoenix_live_view) and npm.

### 4.1 Hook lifecycle

| Callback | When | Note for Gizzard |
| --- | --- | --- |
| `mounted()` | After the view joins, or after a patch adds the element | Late for hydration (2.7) |
| `beforeUpdate(toEl)` | Before the element is patched | `toEl` carries the new attributes. **New in 1.2.10** |
| `updated()` | After the patch | Read `data-*`, reconcile, `flush()` |
| `destroyed()` | Element removed | Dispose now |
| `disconnected()` | Socket lost | Expose as a signal |
| `reconnected()` | Socket back | Full props resync |

Source: `lv:assets/js/phoenix_live_view/view_hook.ts:20-77`.

Rules:

- A hooked element **needs a unique DOM id**. Without one the hook is not created (`lv:assets/js/phoenix_live_view/view.ts:1099-1107`).
- On ordinary controller pages only `mounted` runs, and only for elements present at DOM ready (`lv:guides/client/js-interop.md:536-540`).
- With `phx-update="ignore"`, `updated` fires only when `data-*` attributes changed (`view.ts:663-675`).
- `phx-hook` can now change at runtime (1.2.10, `view.ts:724-749`).

### 4.2 Talking to the server

```ts
const reply = await this.pushEvent("save", { id });               // rejects on failure
const results = await this.pushEventTo(target, "save", { id });   // Promise.allSettled shape
```

- The promise form rejects on disconnect, timeout or server error. The callback form **silently ignores** push errors (`view_hook.ts:85-111`).
- `pushEventTo` resolves to `[{status, value: {reply, ref}}]`, because a selector can match many targets (`view_hook.ts:140-167`).
- `handleEvent` listens on `window` for `phx:<event>` (`view_hook.ts:540-551`). **It is global.** Two islands with the same event name both receive it. The docs say to namespace (`js-interop.md:447-456`).
- `upload(name, files)` and `uploadTo(target, name, files)` feed `allow_upload/3` inputs (`view_hook.ts:561-572`).

**Reply ordering.** For a push that returns a diff, the client clears locks, applies the diff, then resolves the promise (`view.ts:1546-1554`). So `updated()` has run by the time `await pushEvent()` continues. An optimistic action can end right after its `yield` with server truth already in the store.

### 4.3 Locking

`pushHookEvent` locks the hook's own element until the server acknowledges (`view.ts:1850-1854`). What that means depends on the wrapper:

| Hook element | During an in-flight push |
| --- | --- |
| Has `phx-update="ignore"` | `data-*` still updates at once. The ignore branch returns before the lock check (`dom_patch.ts:392-403` before `425`) |
| No `phx-update="ignore"` | The update goes to a detached clone and appears after the ack (`dom_patch.ts:841-862`) |

`live_solidjs` puts the hook on an outer element without `ignore` (`live_solidjs/lib/live_solidjs.ex:81-90`), so its props freeze during a push. The other three put both attributes on one element (`live_vue/lib/live_vue.ex:179-180`, `live_react/lib/live_react.ex:91-92`, `live_svelte/lib/live_svelte.ex:151-152`).

**Recommended:** put `phx-update="ignore"` on the hook element and let Solid's optimistic layer handle in-flight state.

### 4.4 JS commands, DOM hooks, events

| API | Purpose | Source |
| --- | --- | --- |
| `this.js()` | `show`, `hide`, `addClass`, `setAttribute`, `push`, `navigate`, `patch`, `ignoreAttributes`, `exec` | `lv:assets/js/phoenix_live_view/js_commands.ts:87-241` |
| `liveSocket.execJS(el, encoded)` | Run a `%JS{}` command on any element | `lv:assets/js/phoenix_live_view/live_socket.ts:616` |
| `dom.onBeforeElUpdated(from, to)` | Global; return value ignored | `js-interop.md:228-234` |
| `dom.onDocumentPatch(start)` | Wrap a patch, for example in a view transition. Must call `start` | `live_socket.ts:216-238` |
| `dom.onPatchStart` / `onPatchEnd` | Around each patch | `live_socket.ts:239-246` |
| `phx:page-loading-start` / `-stop` | Navigation, form submits, errors | `lv:guides/client/syncing-changes.md:194-216` |
| `phx:navigate` | URL changed; detail has `href`, `patch`, `pop`, `direction` | `live_socket.ts:1728-1730` |
| `phx:before-navigate` | Cancelable with `preventDefault()` | `live_socket.ts:1684-1686` |

`%JS{}` now encodes to JSON (1.2 [changelog](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.18/CHANGELOG.md)). An island can take `on_close={JS.hide(...)}` as an ordinary prop and run it with `this.js().exec(prop)`.

### 4.5 Colocated code

- `<script :type={ColocatedHook} name=".Name">` is extracted at compile time and exported as `hooks` from `phoenix-colocated/my_app` (`lv:lib/phoenix_live_view/colocated_hook.ex:179-188`).
- `ColocatedJS` is the general form. It accepts `name`, `key`, **`extension`** and **`manifest`** (`lv:lib/phoenix_live_view/colocated_js.ex:157-176`).

That means this already extracts a Solid component next to HEEx, with no new machinery:

```heex
<script :type={Phoenix.LiveView.ColocatedJS} name="Counter" key="solid" extension="tsx">
  export default function Counter(props) { return <b>{props.count}</b>; }
</script>
```

The bundler must then compile `.tsx` from `_build/$MIX_ENV/phoenix-colocated/`. Extraction is verified from source (`colocated_js.ex:226-246`). The full path through a bundler is **UNVERIFIED**.

- `Phoenix.Component.MacroComponent` is still `@moduledoc false` (`lv:lib/phoenix_component/macro_component.ex:1-2`). A custom `:type` is possible but relies on a private API.
- Colocated files are written only when the component compiles, so `mix compile` must run before asset builds (`colocated_hook.ex:56-66`).

### 4.6 Portals, streams, ignored attributes

- **`<.portal id target>`** renders a `<template>` and the client moves its content (`lv:lib/phoenix_component.ex:3619-3633`). `LiveViewTest.element/3` cannot see inside it (lines 3578-3597). An island inside a portal should work because the hook mounts on the teleported node. **UNVERIFIED.**
- **Streams** travel under the `stream` key of the diff (`lv:lib/phoenix_live_view/diff.ex:24`, `820`). The client reads `[ref, inserts, deleteIds, reset]`, and each insert is `[key, streamAt, limit, updateOnly]` (`dom_patch.ts:497-499`). Items are rendered as HTML, so an integration must build its own data form of a stream.
- **`JS.ignore_attributes`** stops LiveView from patching named attributes ([1.1 changelog](https://github.com/phoenixframework/phoenix_live_view/blob/v1.1/CHANGELOG.md)).

### 4.7 TypeScript

The client ships types: `HookInterface`, `Hook<T, E>`, `HooksOptions`, `LiveSocketOptions`, `EncodedJS`, and the `ViewHook` class (`lv:assets/js/phoenix_live_view/index.ts:17-23`, `92-103`). The changelog says `@types/phoenix_live_view` is no longer needed.

```ts
import { ViewHook } from "phoenix_live_view";
export class SolidHook extends ViewHook { mounted() { /* ... */ } }
```

Releases 1.2.2, 1.2.3 and 1.2.15 each fixed missing or misplaced declaration files. Pin a version at or above 1.2.15.

### 4.8 New since 1.0 and unused by prior libraries

"Used?" is a text search of each clone's `assets/` and `lib/`.

| Feature | Added | Used by any of the four? |
| --- | --- | --- |
| Colocated hooks and JS | 1.1.0 | No |
| Shipped types, `ViewHook` subclass | 1.1.0 | No; `live_vue` keeps fallback types (`live_vue/assets/phoenixFallbackTypes.ts`) |
| `<.portal>` | 1.1.0 | No |
| `JS.ignore_attributes` | 1.1.0 | No |
| `onDocumentPatch` | 1.1.18 | No |
| `%JS{}` as JSON | 1.2.0 | No; `live_vue` runs encoded commands through `execJS` (`live_vue/assets/attrs.ts:49`) |
| `phx:before-navigate` | 1.2.8 | No |
| `beforeUpdate(toEl)`, dynamic `phx-hook` | 1.2.10 | No |
| Promise `pushEvent` | 1.0.0-rc.8 | Partly |

---

## 5. Build tooling for Phoenix

### 5.1 What `mix phx.new` generates (1.8.19)

- The `esbuild` hex package, pinned to esbuild **0.25.4**, plus Tailwind 4.3.3 (`phx:installer/templates/phx_single/config/config.exs.eex:41-61`).
- `NODE_PATH` set to `deps` and the build path, and `--alias:@=.` (lines 45-48). This is how colocated code resolves.
- No `package.json`. The generated `tsconfig.json` says it assumes "a basic esbuild setup without node_modules".
- `assets.build` runs `compile` first (`mix.exs.eex:96`).
- An `AGENTS.md`, unless `--no-agents-md` is passed (`phx:installer/lib/mix/tasks/phx.new.ex:74`).
- No Vite or Bun option in the task's flags.

**The blocker.** The hex package drives the esbuild CLI. Plugins are "not available from the command line" ([esbuild docs](https://esbuild.github.io/plugins/)). Solid JSX needs a Solid-specific compiler, so the default setup cannot build it.

### 5.2 Options

| Option | What it is | Solid 2 JSX | HMR | SSR in dev | Node needed |
| --- | --- | --- | --- | --- | --- |
| **Default esbuild CLI** | `phx.new` default | No | No | No | No |
| **esbuild via Node script** | `unplugin-solid/esbuild` | Yes | No refresh (README limits it to Vite and Astro) | No | Yes |
| **`phoenix_vite`** 0.6.1 | Igniter installer, dev server, manifest component | Yes, with `@solidjs/vite-plugin` | Yes | Through Vite | Node, or `--bun` |
| **`bun`** hex 2.0.1 | Downloads and runs the Bun binary | Needs a build script with a plugin | No refresh found | No | No, uses Bun |
| **Volt** 0.24.0 | Vite-like toolchain inside the BEAM | **No, Solid 1.x only** | Self-accept only | No Solid SSR documented | No |

#### `phoenix_vite`

- `mix igniter.install phoenix_vite [--bun]` sets up everything (`pvite:README.md`).
- Its Vite plugin does two things: stops full reloads when Elixir files change, and shuts down on closed stdin (`pvite:assets/js/index.ts:7-39`).
- It aliases `phoenix-colocated` in the generated config (`pvite:lib/phoenix_vite/igniter.ex:47`).
- Two of the four prior libraries already depend on it (`live_vue/mix.exs:155`, `live_svelte/mix.exs:124`).

#### Volt

[Volt](https://hex.pm/packages/volt) is an Elixir-native dev server and bundler built on Rust NIFs (OXC, LightningCSS) and QuickBEAM (`volt:README.md`). It needs no Node and has an Igniter installer.

For Solid it runs `babel-preset-solid` **1.9.12** inside QuickBEAM (`volt:lib/volt/plugin/solid.ex:16-20`). It hard-codes `solid-js/web` as the compiler import (lines 146-150). Solid 2 therefore needs a new plugin. `Volt.Plugin` is a public behaviour, so Gizzard could supply one.

#### `bun` package

It is an installer and runner, adapted from the esbuild package (`bunex:README.md`). Its README says to redirect colocated output with `:target_directory`, because `bun` does not honour `NODE_PATH`. Bun's own docs now describe `NODE_PATH` support ([module resolution](https://bun.sh/docs/runtime/module-resolution)). The README may be out of date.

### 5.3 The compiler

- `@solidjs/compiler` is Rust. It ships prebuilt binaries and a WASI fallback (`solid:packages/compiler/README.md:7-20`).
- It returns separate output for `dom` and `ssr`, each with or without `hydratable` (lines 38-60). **Each component must be compiled twice** when SSR is on.
- `hydratable: true` is required on both sides. The Vite plugin's `ssr: true` sets it (`svp:README.md:211-226`).
- HMR uses `transformRefresh` in the same package and a dev-only `solid-js/refresh` runtime (`svp:README.md:1371-1377`).
- Editing a file resets state in that component and below. Parent state survives (`svp:README.md:1379`).

**Escape hatches without a compiler**, and why not to lead with them:

- `@solidjs/h` works with a standard JSX transform, so plain esbuild can build it. But reactive expressions must be wrapped by hand: `{() => props.count}` (`solid:packages/h/README.md:62-74`). Ordinary Solid code would compile and then silently not update.
- `@solidjs/html` uses tagged templates with the same wrapping rule (`solid:packages/html/README.md:22`).

### 5.4 Vite Environment API

- Status: **release candidate**. Some APIs remain experimental ([docs](https://vite.dev/guide/api-environment.html)).
- `RunnableDevEnvironment` with `runner.import(url)` is the "modern replacement for `server.ssrLoadModule`" ([docs](https://vite.dev/guide/api-environment-frameworks.html)).
- The four prior libraries render in dev through an HTTP endpoint on the Vite server (for example `live_solidjs/lib/live_solidjs/ssr/vite_js.ex`). Gizzard can keep that shape and call `server.environments.ssr.runner.import()` behind it.

### 5.5 Recommendation

1. **First: Vite through `phoenix_vite`**, with `@solidjs/vite-plugin`. It is the only option with verified Solid 2 compilation, refresh and SSR.
2. **Zero-config path:**

   ```sh
   mix igniter.install gizzard          # pulls in phoenix_vite; add --bun to avoid Node
   ```

   The installer writes `vite.config`, `tsconfig.json` with `jsxImportSource: "@solidjs/web"`, the hydration script in the root layout, the hook in `app.js`, and one example component.
3. **Second: Volt**, once a Solid 2 plugin exists. It fits an Elixir-first audience well.
4. **Explore: keep stock esbuild.** See opportunity 6 in section 8.

---

## 6. SSR runtimes callable from Elixir

### 6.1 What Solid's server build needs

- Pure ES modules importing `solid-js`, `seroval` and `seroval-plugins` ([dist/server.js](https://unpkg.com/@solidjs/web@2.0.6/dist/server.js)).
- The `node`, `deno` or `worker` export condition. The default condition is the **browser** build (`solid:packages/web/package.json`, `exports`). A bundle made with the wrong condition fails at render time.
- `setImmediate` is optional, with a timer fallback (`server.ts:6079-6083`).
- `node:async_hooks` is needed only for `@solidjs/web/storage`, which is a separate entry (`solid:packages/web/storage/src/index.ts:1-12`). A props-only island can skip it.
- `engines.node` is `>=22.12.0`.

So the synchronous path needs very little from the host. That is what makes embedded engines plausible.

### 6.2 Options

| Runtime | Model | Pool | Failure modes | Runs Solid 2 server build? |
| --- | --- | --- | --- | --- |
| **`nodejs`** 3.2.0 | External Node over a port, JSON lines | poolboy, 4 workers, no overflow (`njs:lib/nodejs/supervisor.ex:5`, `102-107`) | See 6.3 | Yes in principle: Node is a first-class export condition. Not run here |
| **QuickBEAM** 0.11.3 | QuickJS-NG in a NIF, one GenServer per runtime | `ContextPool`, or a pool of runtimes | Memory limit and reduction limit per context (`qb:README.md:250-265`) | **UNVERIFIED.** `live_vue` ships Vue SSR on it (`live_vue/lib/live_vue/ssr/quick_beam.ex`) |
| **QuickBEAM.VM** | JavaScript interpreted *on the BEAM* | Pinned program, fresh heap per call | Step, memory and time limits. Implements a JS **subset** (`qb:README.md:80-82`) | **UNVERIFIED**, higher risk |
| **`deno_rider`** 0.2.1 | Deno in a Rustler NIF | One process per runtime; build your own | No npm support; bundle first (`deno:README.md`, FAQ). Open glibc 2.38 issue on Debian ([#4](https://github.com/aglundahl/deno_rider/issues/4)) | **UNVERIFIED** |
| **`quickjs_ex`** | QuickJS NIF | | **Deprecated** in favour of QuickBEAM; repository archived ([repo](https://github.com/dannote/quickjs_ex)) | Do not use |
| **Bun** | External process | None in the `bun` package | You own the protocol | Bun resolves the `node` condition ([docs](https://bun.sh/docs/runtime/module-resolution)). Not run here |

### 6.3 Details worth designing around

**`nodejs`**

- One render per worker at a time. `max_overflow: 0` means the fifth concurrent render waits.
- The default timeout is 30 seconds (`supervisor.ex:4`). That is far too long for a page render. Set one near a second and fall back to client rendering.
- A timed-out worker is killed, not reused (`supervisor.ex:45-53`).
- **CVE-2026-33872**: before 3.1.4, a race could return one request's response to another ([advisory](https://github.com/revelrylabs/elixir-nodejs/security/advisories/GHSA-rwcr-rpcc-3g9m)). Three of the four prior libraries allow `~> 3.1` as optional and `live_svelte` requires `~> 3.1`; that range includes affected versions. **Gizzard should require `>= 3.1.4`.**

**QuickBEAM**

- Its published figures: about 600 µs to start a runtime, and 10-20 µs for small calls (`qb:bench/README.md`, Apple M1 Pro). These are the authors' numbers. I did not reproduce them.
- Data crosses as BEAM terms, not JSON (`qb:README.md:438-455`). `nil` and `undefined` both become `nil`.
- `live_vue`'s adapter uses **one** runtime for the whole app (`quick_beam.ex:48-52`), so renders queue behind each other. Use a pool.
- An earlier NIF symbol clash with LazyHTML on macOS is closed ([#10](https://github.com/elixir-volt/quickbeam/issues/10)). LazyHTML is in every new Phoenix app, so keep a test for it.
- QuickJS has no JIT. For heavy components Node may be faster. **UNVERIFIED** for Solid.

### 6.4 Recommendation

Define a small behaviour with `init/1`, `children/1` and `render/2`, copying `Inertia.SSR.Adapter` (`inertia:lib/inertia/ssr/adapter.ex`). Ship:

1. A Vite adapter for development.
2. A Node adapter for production, as the safe default.
3. A pooled QuickBEAM adapter, after a spike proves it renders Solid 2.

In all cases: a short timeout, a telemetry span, and **client rendering on failure** instead of a failed page.

---

## 7. Other ways to bridge server and client

### Inertia.js for Phoenix (`inertia` 3.4.0)

Controllers return a component name and props, and the client swaps pages without a client router. Props have rich loading rules: optional, deferred, merge, once, scroll and, since 3.4.0, live props refreshed by Channel events (`inertia:CHANGELOG.md`, `inertia:README.md:264-730`). There is no `@inertiajs/solid` on npm; a community `inertia-adapter-solid` is at 1.0.0-beta.9.
**Lesson:** give props a loading policy in Elixir. Deferred props map directly onto LiveView's `assign_async` and Solid's `<Loading>`. Also copy its fixes: escape `<` in embedded JSON (3.0.1), and offer safe big integers (3.1.0).

### `live_state` (0.9.0)

A Channel holds state. Clients dispatch events and receive JSON Patch updates (`lstate:README.md`). It targets custom elements embedded in sites you do not control. The last release was October 2025.
**Lesson:** separate *encoding* (a protocol, before diffing) from *serialization*. A version number on each patch lets a client detect a gap and ask for full state. The version idea is my recommendation, not a claim about its wire format.

### LiveView Native

One LiveView serves SwiftUI or Jetpack Compose through format-specific templates. The repository is **archived**. Its last stable release is 0.3.1, and 0.4.0 stopped at rc.1 in March 2025 ([hex](https://hex.pm/packages/live_view_native)).
**Lesson:** it needed a separate client per platform, each tracking LiveView internals. Gizzard should depend only on the public hook API and documented attributes.

### Hologram (0.13.3)

Elixir code is compiled to run in the browser. *Actions* run on the client and *commands* on the server. An optional data layer syncs entities to a local copy ([architecture](https://hologram.page/docs/architecture)).
**Lesson:** the action/command split is a clear way to name where code runs. Gizzard's docs should be as explicit: Solid state is local, assigns are authoritative, events cross the line.

### `phoenix_vapor` (0.6.1, experimental)

Vue templates compile into LiveView's own `%Rendered{}` structs, so most modes need no client framework (`vapor:README.md:5-7`). Hybrid mode sends props in a data attribute. A function marked `"use server"` runs optimistically in the browser, then sends an event (`vapor:guides/features/hybrid.md:68-87`). When the server declines, the optimistic value disappears.
**Lesson:** its hybrid rules are the best prior description of optimistic islands on LiveView: hold server props until the last in-flight action answers, then server truth wins. Solid 2 provides this in the framework.

### Custom elements with LiveView

LiveView exports `createHook(el, callbacks)` for use in `connectedCallback` (`lv:assets/js/phoenix_live_view/index.ts:25-70`). Attributes carry data, and `JS.ignore_attributes` protects client-owned ones.
**Lesson:** the browser provides lifecycle outside LiveView. An optional `<gizzard-island>` element could make islands work on controller pages, where hooks get only `mounted`. Shadow DOM is the default in `@solidjs/element` and would cut off Tailwind, so use light DOM.

### Astro islands

HTML is static by default. `client:load`, `client:idle` and `client:visible` choose when each island starts ([docs](https://docs.astro.build/en/concepts/islands/)). Its Solid renderer is the closest existing code to what Gizzard needs (`astro:packages/renderers/solid-js/src/`).
**Lesson:** copy the server half: per-page render ids, `renderToStream` awaited, `onHead` styles deduplicated across islands (`astro:packages/renderers/solid-js/src/server.ts:63-92`, `208-235`). For timing, delay *client-only* islands freely, but hydrate server-rendered ones at load.

### htmx-style approaches

The server returns HTML fragments, and attributes describe requests and swaps ([README](https://github.com/bigskysoftware/htmx)). Morphing extensions such as [Idiomorph](https://github.com/bigskysoftware/idiomorph) keep DOM state.
**Lesson:** LiveView already covers this ground. Most UI should stay HEEx. Gizzard's docs should say when *not* to use an island, and slots should pass server HTML through without converting it to data.

### React Server Components

Components render ahead of time in a separate environment, and client components fill in interactivity ([docs](https://react.dev/reference/rsc/server-components)). Solid 2 has its own experimental version, where server HTML morphs in place and client slots keep state (`solid:documentation/solid-2.0/11-server-components.md`).
**Lesson:** its "single-copy" rule is worth adopting: content travels as HTML *or* data, never both. Today an SSR island sends props twice, as HTML and as `data-props`. Solid's frames wire is excluded from 2.0's stability promise, so do not build on it.

### Qwik resumability

Listeners and state are serialized into HTML, so the client resumes without re-running components ([docs](https://qwik.dev/docs/concepts/resumable/)).
**Lesson:** Solid hydrates and cannot resume. The useful part is event capture before code loads. Solid's hydration script already queues `click` and `input` events for replay (`solid:packages/web/src/server.ts:6067-6073`). Include it in the layout and add event names as needed.

---

## 8. Opportunities, ranked

Each is absent from `live_vue`, `live_react`, `live_svelte` and `live_solidjs`, based on reading their hooks and searching their `assets/` and `lib/`. Rank weighs user value against risk.

| # | Opportunity | Evidence it is feasible | Risk |
| --- | --- | --- | --- |
| 1 | **Isolated islands.** One crashing or slow island never affects another | RUN: halt and hold both reproduced, and both avoided with a boundary and `flush()` (2.4) | Low |
| 2 | **Optimistic updates that roll back.** `action` around `pushEvent` | RUN: 1 → 99 → 2 on confirm, back to 2 on reject, no flicker. Ordering confirmed at `view.ts:1546-1554` | Low |
| 3 | **Hydrate before the socket connects.** Interactive at page load, with matching dead-render props | Solid wants eager hydration (#3845). `ignore` preserves children through the join (`dom_patch.ts:392-403`) | Medium: needs a prototype |
| 4 | **Fine-grained props by default**, with a dev warning for missing row keys | RUN: section 3.1. `live_solidjs` re-creates every row today | Low |
| 5 | **Colocated Solid components in HEEx** through `ColocatedJS` with `extension="tsx"` | `colocated_js.ex:172-176`, `226-246` | Medium: bundler path and editor support |
| 6 | **Solid on stock `phx.new` esbuild, with no Node.** Compile JSX in Mix, let esbuild bundle the output | Two routes below | High |
| 7 | **An agent feedback loop.** Expose Solid's diagnostics to agents and tests | `/__solid/diagnostics` answers `whyDidRun` and costs (`svp:README.md:143-159`) | Low |
| 8 | **Shared context across islands** through a page-level owner | RUN for ownership; context INFERRED (2.5) | Low |
| 9 | **Typed props from Elixir.** Generate `.d.ts` from `attr` declarations or Ash resources | No match for type generation in the four clones. LiveView ships client types to build on | Medium: Ash part belongs to another report |
| 10 | **`%JS{}` commands as callback props** | JSON encoding is official since 1.2.0 | Low |
| 11 | **Deferred props.** `assign_async` drives `<Loading>` | A computation may return a Promise (`MIGRATION.md:324-340`). The mapping is INFERRED | Medium |
| 12 | **Unsaved-changes guard** through `phx:before-navigate` | `live_socket.ts:1684-1686`, since 1.2.8 | Low |

### Notes on the top items

**2. Optimistic updates.** The user-facing shape could be:

```tsx
const [todos, setTodos] = createOptimisticStore(() => props.todos, []);
const add = action(function* (text: string) {
  setTodos(t => { t.push({ id: tempId(), text }); });
  yield live.pushEvent("add", { text });   // rejects on failure, so the write reverts
});
```

The server stays unaware. `handle_event/3` updates assigns as usual. Whether the temporary row pairs cleanly with the server's row depends on ids; test this case.

**3. Early hydration.** Known hazards to test: nested LiveViews that join later, `live_session` navigation, and sticky views. If early hydration fails for one island, fall back to `render()` for that island.

**6. No-Node builds.** Two routes exist:

- *NIF.* The compiler crate has a host-independent `compile()` and builds without Node bindings (`solid:packages/compiler/README.md:183-203`). It is MIT licensed. But the crate is `publish = false`, its Rust API is declared unstable, and one feature uses git dependencies (`solid:packages/compiler/Cargo.toml`).
- *QuickBEAM.* Volt already runs Solid 1's Babel preset this way (`volt:lib/volt/plugin/solid.ex`). `@solidjs/babel-plugin` would be the Solid 2 equivalent. **UNVERIFIED.**

A custom Mix compiler would write plain JS where esbuild's `NODE_PATH` already looks (5.1). Users would lose component HMR. This would be the best first-run experience of any library here, but it should not block a first release.

**7. Agent experience.** Solid already ships skills and coded errors with file and line. Phoenix generates `AGENTS.md`. Gizzard can connect them: a usage-rules file, a Mix task that queries the dev endpoint, and test helpers that fail on Solid diagnostics such as `STRICT_READ_UNTRACKED`. The three rules in Solid's own skill are the right starting content: do not destructure props, effects take two functions, write stores through drafts (`solid:packages/solid/skills/solid-2.0/SKILL.md`).

### Decisions this evidence supports

| Decision | Recommendation |
| --- | --- |
| Solid version | 2.x only. Supporting 1.9 doubles the store, effect and compiler code |
| Minimum LiveView | 1.2, for `beforeUpdate(toEl)`, `%JS{}` encoding and types |
| Props transport | Changed top-level props plus keyed `reconcile`; JSON Patch later |
| Hook element | One element with both `phx-hook` and `phx-update="ignore"` |
| Build | Vite first, Volt second |
| SSR | Adapter behaviour; Node default; QuickBEAM after a spike |

---

## 9. How the RUN results were produced

Node 24.22.3 fetched published files from unpkg and imported them from memory. Nothing was written to disk. All runs used **development** builds, so they show behaviour and counts, not speed. I ran no timing benchmarks.

| Run | Package | Observed output |
| --- | --- | --- |
| Store updates | `@solidjs/signals@2.0.6` | Table in 3.1 |
| Root `id` change | same | `Cannot reconcile states with different identity` |
| Wrong key | same | Key `id`: the proxy for `u0` now reads `new`. Key `uuid`: still reads `u0` |
| `move` as two splices | same | 0 rows re-created; order `u3,u0,u1,u2` |
| Halt | same | Guarded error: B updates to 5. Unguarded error: B's next write ignored, `[REACTIVITY_HALTED]` |
| Cross-island hold | same | Same tick: `B=1` only after A resolved. With `flush()` between: `B=1` at once |
| Nested root | same | Disposed with its parent |
| Optimistic store | same | Confirmed: `1 99` then `2`. Rejected: `99` then `2` |
| 1.9 array assignment | `solid-js@1.9.21` store | Plain set: 5 rows re-created. `reconcile`: 0 |

The halt code also runs in production builds: `effect.ts:178-183` calls `haltReactivity` when `__DEV__` is false. I confirmed that by reading, not by running.

### Not verified

- Solid 2's server build on QuickBEAM, `deno_rider` or Bun.
- Hydration before `liveSocket.connect()` in a real browser with LiveView.
- An island inside `<.portal>`.
- `ColocatedJS` with `extension="tsx"` through Vite or Volt.
- Relative speed of `reconcile` and JSON Patch on large props.
- QuickBEAM's published performance figures.
