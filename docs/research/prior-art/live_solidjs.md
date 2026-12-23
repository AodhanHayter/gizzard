# live_solidjs: prior-art audit

`youfun/live_solidjs` defines the functionality Gizzard must match. This report covers what it does, what it only claims to do, and what breaks when it runs.

**How to read citations.** A bare `path:LINE` refers to `youfun/live_solidjs` at `28643db64c241de335391ef3fe460a19a913f7f3` (branch `main`, version 0.0.1). `[0.0.2]` marks a path on the unmerged branch `0.0.2` at `35756379e283cdc3ccf1a2d1667fde09b221d790`. "**Ran**" means the behaviour was executed for this audit (method in [section 13](#13-test-suite-what-passes-and-what-it-covers)). "Inferred" means it was read from the code but not executed.

## The five facts that matter most

1. **SSR never hydrates.** On a dead view, or in any LiveView that does not pass `socket={@socket}`, `mounted()` throws and the component stays inert. In a LiveView that does pass the socket, the client appends a second copy next to the server copy. **Ran** in Chromium against the repo's own examples app.
2. **The Quick Start triggers that failure.** `socket` is not in its snippets, SSR defaults to on, and an unset `ssr_module` still emits `data-ssr`.
3. **Props are resent whole.** 0.0.1 has no props diffing. The client then *merges* maps, so a key the server removes stays in the browser. This breaks the repo's own flash demo.
4. **Server validation errors never reach `useLiveForm`** when it is used as the example shows (`() => props.form`). **Ran**: the server sent three errors and the UI showed none.
5. **There are two feature sets.** The unmerged `0.0.2` branch has 20 more commits: props diffing, `s-on:` handlers, named slots, a sigil, a prop schema DSL and five more hooks. It fixes some of the bugs above and adds new ones. "Parity with live_solidjs" needs a decision on which one is meant.

---

## 1. Snapshot

| Item | Value | Source |
|---|---|---|
| Repo | https://github.com/youfun/live_solidjs, not a GitHub fork | `gh repo view` |
| Pinned SHA | `28643db64c241de335391ef3fe460a19a913f7f3`, the only commit on `main`, "Initial commit", 2025-11-23 | `git log` |
| Tag | `v0.0.1` | `git tag` |
| Other branch | `0.0.2` at `35756379`, 20 commits ahead, last commit 2026-02-06, never merged, tagged or published | `gh api repos/youfun/live_solidjs/commits?sha=0.0.2` |
| Hex | 0.0.1 only, published 2025-11-20; 335 downloads in total, 13 in the last week | https://hex.pm/api/packages/live_solidjs |
| npm | Not published (404). Consumed as `file:../deps/live_solidjs` | `assets/copy/package.json:18` |
| Maintainers | One contributor, `youfun`; `mix.exs` lists "OpenMind" | `mix.exs:65` |
| Adoption | 4 stars, 0 forks, 0 issues, 0 pull requests, 0 releases | `gh` |
| CI | Workflow present, but GitHub reports no runs | `.github/workflows/tests.yml:1-61` |
| License | MIT | `LICENSE.md` |

The version numbers disagree: `mix.exs:5` says 0.0.1 and `package.json:3` says 0.1.0. `package.json:18` points at a different repository (`openmindw/live_phoenix`). `CHANGELOG.md` is empty.

The published Hex package has the same `lib/` and live JS sources as `main`. It also ships seven leftover `.bak` files such as `assets/js/live_solidjs/hooks.jsx.bak` (**Ran**: diff of the Hex tarball).

**Size**

| Part | Lines |
|---|---|
| Elixir library (`lib/`) | 1,138, of which `encoder.ex` is 502 |
| JS library, without tests | 1,801, of which `useLiveForm.tsx` is 530 |
| JS tests | 1,247 |
| Elixir tests | 180 |

**Elixir dependencies** (`mix.exs:36-61`, locked versions from `mix.lock`)

| Package | Requirement | Locked | Notes |
|---|---|---|---|
| `phoenix_live_view` | `>= 0.18.0` | 1.0.17 | No upper bound. The code also depends on `LiveStream` internals (`lib/live_solidjs.ex:154-177`), so the true range is narrower |
| `phoenix` | `>= 1.7.0` | 1.7.21 | |
| `phoenix_html` | `>= 3.3.1` | 4.2.1 | |
| `jason` | `~> 1.2` | 1.4.4 | Hard-coded in `lib/live_solidjs.ex:126` |
| `telemetry` | `~> 0.4 or ~> 1.0` | 1.3.0 | |
| `nodejs` | `~> 3.1`, optional | 3.1.3 | Production SSR |
| `floki` | `>= 0.30.0`, optional | 0.38.0 | Test helper |
| `ecto`, `phoenix_ecto` | optional | 3.13.5, 4.7.0 | Form encoding |

**npm** (`package.json:26-35`, locked from `package-lock.json`): `solid-js` 1.9.10, `vite` 5.4.21, `vite-plugin-solid` 2.11.10, `vitest` 2.1.9, `typescript` 5.9.3, `jsdom` 24.1.3. The app template asks for `vite ^6.3.3` and `solid-js ^1.8.0` (`assets/copy/package.json:14,23`), so the library is tested on a different Vite major from the one users get. `solid-js` is a dev dependency only, not a peer dependency.

---

## 2. Feature inventory

Maturity: **solid**, **partial**, **broken**, or **doc-only** (documented but missing).

| Feature | Elixir | JS | How it works | Maturity |
|---|---|---|---|---|
| Render a component | `lib/live_solidjs.ex:22-92` | `hooks.tsx:73-123` | `<.solid name>` emits a hook div; the hook looks the name up in a map | solid without SSR |
| Reactive props | `lib/live_solidjs.ex:32,57,84` | `hooks.tsx:85,145-150` | Full JSON in `data-props`; each key is written with `setProps(key, value)` | partial: stale keys, rows rebuilt |
| Props diffing | none | none | Advertised as "efficiently diffed" (`guides/basic_usage.md:68`) | doc-only in 0.0.1 |
| `Encoder` protocol | `encoder.ex:1-502` | | Structs must opt in; `@derive` with `only`/`except` | solid |
| Ecto form encoding | `encoder.ex:123-342` | | Values, nested errors and validity from a changeset | solid |
| Streams | `lib/live_solidjs.ex:138-198` | `jsonPatch.ts:206-255`, `hooks.tsx:153-159` | Stream operations become JSON-Patch-like tuples with `$$dom_id` paths | broken for initial items |
| Default slot | `slots.ex:7-20` | `hooks.tsx:48-58` | HTML rendered on the server, base64, then `innerHTML` in a wrapper div | partial: not UTF-8 safe, never updates |
| Named slots | `slots.ex:16-17` raises | | | absent (added in 0.0.2) |
| `phx-*` inside components | | | LiveView's own delegated listeners | solid |
| `useLiveSolidJS()` | | `context.tsx:25-31` | Solid context holding six bound hook methods | solid |
| Server push events | | `hooks.tsx:64-65` | `handleEvent` and `removeHandleEvent` | solid; cleanup is manual |
| `Link` | | `link.tsx:13-33` | Emits `data-phx-link` attributes | solid; leaks invalid attributes |
| `useLiveForm` | `encoder.ex:123` | `useLiveForm.tsx:191-493` | Local store, debounced change event, server reconcile | broken: errors are lost |
| `useField`, `useArrayField` | | `useLiveForm.tsx:509-530` | Context lookups | broken: typed but not exported |
| `useLiveUpload` | `encoder.ex:456-502` | `useLiveUpload.ts:51-234` | Hidden file input handled by LiveView's upload code | solid without SSR |
| SSR in development | `ssr/vite_js.ex:20-44` | `vite-plugin.ts:102-131` | HTTP POST to a Vite middleware | HTML is produced; client takeover is broken |
| SSR in production | `ssr/node_js.ex:12-40` | `server.tsx:36-49` | `NodeJS.call!` on a built bundle | HTML is produced; client takeover is broken |
| Hydration | `lib/live_solidjs.ex:87` | `hooks.tsx:118-119` | | **broken** |
| Lazy loading | | examples only, `lazy.jsx:1-15` | Solid's `lazy` and `Suspense` | broken after `phx.digest` |
| HMR on `.ex`/`.heex` edits | | `vite-plugin.ts:62-101` | Invalidates Vite modules that track the file | solid (inferred) |
| Asset tags | `reload.ex:14-50` | | Vite tags in dev, slot content in production | partial: dead React preamble |
| Installer | `lib/mix/tasks/setup.ex` | | Copies template files that do not exist yet | partial: undocumented, odd name |
| Test helper | `test.ex:76-101` | | Parses the rendered div with Floki | solid |
| Telemetry | `ssr.ex:45` | | Span `[:live_solidjs, :ssr]` | solid |
| Gettext errors | `encoder.ex:325-341` | | Optional `:gettext_backend` | solid (inferred) |
| Shared props | | | | absent (partial in 0.0.2) |

---

## 3. Developer API, Elixir side

### `LiveSolidJS.solid/1` (`lib/live_solidjs.ex:22`)

A plain function component. It declares no `attr` or `slot`, and `LiveSolidJS.__components__()` returns `%{}` (**Ran**). There is therefore no compile-time check for a missing `name`, no editor completion and no generated attribute docs.

```heex
<.solid name="Counter" count={@count} socket={@socket} ssr={true} class="w-full" id="counter" />
```

| Attribute | Meaning | Line |
|---|---|---|
| `name` | Key in the JS component map | 35, 83 |
| `id` | DOM id; otherwise generated from a process counter | 82, 128-134 |
| `class` | Class on the wrapper | 89 |
| `ssr` | Overrides the compile-time default | 17, 25 |
| `socket` | Used only to work out whether the render is connected. Optional in the docs, required in practice | 24 |
| anything else | A prop, a stream or a slot, chosen by the value's shape | 103-109 |

The prop namespace collides with the control names: a component cannot receive props called `id`, `class`, `ssr`, `name` or `socket` (line 103).

Runtime behaviour: everything except the `ssr` default happens on each render. The `ssr` default uses `compile_env` (line 17), so changing it requires recompiling the dependency.

### `LiveSolidJS.Encoder` (protocol, `lib/live_solidjs/encoder.ex:1-81`)

```elixir
defmodule User do
  @derive {LiveSolidJS.Encoder, only: [:name, :email]}
  defstruct [:name, :email, :password]
end

LiveSolidJS.Encoder.encode(form, nillify_not_loaded: true)
```

| Implementation | Behaviour | Line |
|---|---|---|
| Integer, Float, BitString, Atom | Passed through | 84-98 |
| List, Map | Recursive | 101-113 |
| Date, Time, NaiveDateTime, DateTime | ISO 8601 string | 116-121 |
| `Phoenix.HTML.Form` | `%{name, values, errors, valid}` | 123-342 |
| `AsyncResult` | `%{ok, loading, failed, result}`; unwraps `{:error, _}` and `{:exit, _}` | 435-452 |
| `UploadConfig`, `UploadEntry` | Selected fields, with errors attached to each entry | 456-502 |
| Any struct without an implementation | Raises, with instructions for deriving | 360-394 |
| Tuples, PIDs, refs | Passed through, so `Jason` raises later with a less helpful error | 396-400 (**Ran** for tuples) |

`@derive` validates `only`/`except` keys at compile time (402-431).

### `LiveSolidJS.SSR` (behaviour, `lib/live_solidjs/ssr.ex`)

```elixir
@callback render(component_name, props, slots) :: render_response | no_return
```

| Module | Purpose | Line |
|---|---|---|
| `LiveSolidJS.SSR.NodeJS` | `NodeJS.call!({file, "render"}, [name, props, slots], binary: true, esm: true)` | `ssr/node_js.ex:12-40` |
| `LiveSolidJS.SSR.NodeJS.server_path/0` | `priv` directory of the running application | `ssr/node_js.ex:42-45` |
| `LiveSolidJS.SSR.ViteJS` | POST to `<vite_host>/ssr_render` through `:httpc` | `ssr/vite_js.ex:20-44` |
| `LiveSolidJS.SSR.ViteJS.vite_path/1` | Joins a path to the Vite host; raises when unset | `ssr/vite_js.ex:49-66` |
| `LiveSolidJS.SSR.NotConfigured` | Exception | `ssr.ex:1-5` |

### `LiveSolidJS.Reload.vite_assets/1` (`lib/live_solidjs/reload.ex:14`)

```heex
<LiveSolidJS.Reload.vite_assets assets={["/js/app.js", "/css/app.css"]}>
  <link phx-track-static rel="stylesheet" href={~p"/assets/app.css"} />
  <script type="module" phx-track-static src={~p"/assets/app.js"}></script>
</LiveSolidJS.Reload.vite_assets>
```

`assets` accepts `.css`, `.js` and `.ts` only. A `.jsx` or `.tsx` entry is dropped silently (19, 25).

### `LiveSolidJS.Test.get_solid/2` (`lib/live_solidjs/test.ex:76`)

```elixir
solid = LiveSolidJS.Test.get_solid(view, name: "Counter")
assert solid.props["count"] == 10
```

It returns `props`, `component`, `id`, `slots`, `ssr` and `class`. The docs also promise `:handlers` (lines 36 and 55), but the function never returns that key (90-97).

### Mix task

The module is `Mix.Tasks.LiveSolidJS.Setup`, so the command is **`mix live_solid_js.setup`** (**Ran**: `mix help`). No README or guide mentions it. It copies `assets/copy/**` into `assets/` and skips files that exist (`lib/mix/tasks/setup.ex:10-27`). It does not touch `app.js`, `mix.exs`, `config/`, the root layout or `application.ex`.

### Config keys (`config :live_solidjs`)

| Key | Default | Read at | Line |
|---|---|---|---|
| `ssr` | `true` | compile time | `lib/live_solidjs.ex:17` |
| `ssr_module` | `nil` | runtime, and in `mix.exs` to add `:inets` | `ssr.ex:37`, `mix.exs:24-28` |
| `ssr_filepath` | `"./solidjs-components/server.js"` | runtime | `ssr/node_js.ex:13` |
| `vite_host` | `nil` | runtime; also decides dev or production asset tags | `ssr/vite_js.ex:50`, `reload.ex:33` |
| `gettext_backend` | `nil` | runtime | `encoder.ex:326` |

---

## 4. Developer API, JS side

Package entry points (`package.json:7-14`): `live_solidjs`, `live_solidjs/server`, `live_solidjs/vite-plugin`. All three resolve to raw `.ts`/`.tsx` source. There is no build step.

| Export | In runtime (`index.ts`) | In types (`index.d.mts`) |
|---|---|---|
| `getHooks` | yes (1) | **no** |
| `useLiveSolidJS` | yes (2) | yes (36) |
| `LiveSolidJSProvider` | yes (2) | **no** |
| `Link` | yes (3) | yes (37) |
| `useLiveForm`, `LiveFormProvider` | yes (4) | yes (40) |
| `useField`, `useArrayField` | **no** | yes, through `export *` (40) |
| `useLiveUpload` | yes (5) | yes (43) |

Because the types promise `useField` and `useArrayField`, code using them type-checks and then fails at runtime or bundling.

### `getHooks(components)` (`hooks.tsx:71`)

```js
import components from "../solidjs-components";
import { getHooks } from "live_solidjs";
const liveSocket = new LiveSocket("/live", Socket, { hooks: { ...getHooks(components) } });
```

It takes a static name-to-component map. There is no `resolve` function, no async lookup and no `import.meta.glob` support. An unknown name is not checked: Solid throws `Cannot read properties of undefined (reading 'name')` (**Ran**).

### `useLiveSolidJS()` (`context.tsx:25`)

```tsx
const { pushEvent, pushEventTo, handleEvent, removeHandleEvent, upload, uploadTo } = useLiveSolidJS();
```

Six methods (`index.d.mts:3-22`). The hook element and `liveSocket` are not exposed, which the author notes as a gap in `useLiveUpload.ts:98-127`.

### `Link` (`link.tsx:13`)

```jsx
<Link href="/about">Reload</Link>
<Link patch="/users?sort=name">Patch</Link>
<Link navigate="/dashboard" replace>Navigate</Link>
```

### `useLiveForm(formAccessor, options)` (`useLiveForm.tsx:191`)

```jsx
const form = useLiveForm(() => props.form, { changeEvent: "validate", submitEvent: "submit" });
<input type="text" {...form.field("owner.name").inputAttrs()} />
<For each={form.fieldArray("team_members").fields()}>{(m) => <input {...m.field("name").inputAttrs()} />}</For>
```

| Option | Default | Line |
|---|---|---|
| `changeEvent` | `null` (no server validation) | 196 |
| `submitEvent` | `"submit"` | 197 |
| `debounceInMiliseconds` (spelled this way) | `300` | 198 |
| `prepareData` | identity | 199 |

Return value: `isValid`, `isDirty`, `isTouched`, `isValidating`, `submitCount`, `initialValues`, `field`, `fieldArray`, `submit`, `reset` (472-490). A field has `value`, `errors`, `errorMessage`, `isValid`, `isDirty`, `isTouched`, `inputAttrs`, `field`, `fieldArray` and `blur` (347-372). An array field adds `add`, `remove`, `move` and `fields` (390-421). Paths are typed template-literal types (50-126).

### `useLiveUpload(config, options)` (`useLiveUpload.ts:51`)

```jsx
const { entries, showFilePicker, addFiles, submit, cancel, clear, progress, inputEl, valid } =
  useLiveUpload(() => props.upload, { changeEvent: "validate", submitEvent: "save" });
```

### Vite plugin (`vite-plugin.ts:59`)

| Option | Default | Line |
|---|---|---|
| `path` | `"/ssr_render"` | 109 |
| `entrypoint` | `"./js/server.js"` | 110 |

### `getRender(components)` (`server.tsx:36`)

```js
export const render = getRender(components); // render(name, props, slots) -> string
```

---

## 5. Architecture and data flow

### One prop change, end to end

1. `assign(socket, :count, 11)` marks `count` as changed, and LiveView calls `LiveSolidJS.solid/1` with `__changed__: %{count: ...}`.
2. `extract/2` sorts every assign into props, streams or slots, and reports whether any of them changed (`lib/live_solidjs.ex:94-101`, `key_changed/2` at 111-112).
3. `Encoder.encode/2` walks **all** props, not only the changed ones, and runs even when no prop changed (line 57).
4. `computed_changed` marks `props` as changed (65-77), so HEEx re-evaluates `data-props={"#{json(@props)}"}` (line 84). `json/1` calls `Jason.encode!` with `escape: :html_safe` (126).
5. LiveView sends one dynamic string containing the full props JSON. **Ran**: changing `count` resent the unchanged `user` map too.
6. morphdom patches the attribute on the outer div. The inner div has `phx-update="ignore"` (line 90), so Solid's DOM is left alone.
7. LiveView calls the hook's `updated()` (`hooks.tsx:125`), which parses the whole JSON (137-140).
8. For each key that is not a stream, it calls `this._setProps(key, newProps[key])` (146-150).
9. The Solid store notifies the computations that read `props.count`. `<Component {...props}>` (`utils.tsx:13`) compiles to a reactive `mergeProps`, so `props.count` stays live inside the component.
10. The DOM text node is updated.

### Topic by topic

**Encoding and diffing.** Full JSON on every change in 0.0.1. There is no `data-props-diff`, no `use_diff` flag and no `Jsonpatch` dependency.

**Wire shape** (**Ran**):

```html
<div id="A-1" data-name="A" data-props='{"count":1,"user":{...}}' data-streams-diff="[]"
     data-slots="{}" phx-hook="SolidHook" class="">
  <div id="A-2-content" phx-update="ignore"></div>
</div>
```

The outer and inner ids differ (`A-1`, `A-2-content`) because the template calls `id/1` twice and each call advances the counter (82, 90, 131-133). An empty `class=""` is always emitted.

**Generated ids are unstable in comprehensions.** Adding one row to a `:for` list changed the ids of the existing rows from `Row-3, Row-5` to `Row-9, Row-11, Row-13` (**Ran**, LiveView 1.0.17). Every row is then destroyed and remounted, losing client state. The comment at 129-130 says `id/1` runs once per LiveView lifecycle; that does not hold here.

**Hook lifecycle.**

| Callback | Behaviour | Line |
|---|---|---|
| `mounted` | Parse props, build the store, apply streams, build the tree, then `hydrate` or `render` | `hooks.tsx:73-123` |
| `updated` | Set non-stream keys, then patch streams. Ignores slots and removed props | 125-161 |
| `destroyed` | Waits for the next `phx:page-loading-stop` before disposing | 163-171 |
| `reconnected`, `disconnected` | Not implemented. A reconnect goes through `updated()` with full props | |

Removing a component with `:if` fires no page-loading event, so it is not disposed until the next navigation. live_vue has the same problem open as [#142](https://github.com/Valian/live_vue/issues/142).

**SSR pipeline.**

1. SSR runs when the render is initial, not connected, and `ssr` is true (`lib/live_solidjs.ex:23-25`).
2. `SSR.render/3` wraps the configured module in a telemetry span (`ssr.ex:36-56`). It can split off preload links at `<!-- preload -->`, but nothing generates that marker in 0.0.1, and `solid/1` never emits the links.
3. In development, `ViteJS` posts to the middleware, which calls `ssrLoadModule` on each request (`vite-plugin.ts:111-130`).
4. In production, `NodeJS` calls the built bundle.
5. `getRender` uses the synchronous `renderToString` (`server.tsx:47`). `renderToStringAsync` and `renderToStream` are not available, so `createResource` data is not awaited.

**Hydration.** Broken in every configuration tested. Details in [section 12](#12-solidjs-correctness-review).

**Slots.** `render_slot` output is trimmed and base64-encoded (`slots.ex:23-37`). The client decodes with `atob` and wraps the result in `<div innerHTML>` (`hooks.tsx:55-57`). Consequences:

- `héllo 中` renders as `hÃ©llo ä¸­` (**Ran**). live_vue fixed the same bug in [#102](https://github.com/Valian/live_vue/issues/102).
- Slot changes are sent to the browser but `updated()` never reads `data-slots` (**Ran**).
- A nested `<.solid>` in a slot arrives as raw HTML inside an ignored container. The FAQ says this is unsupported (`guides/faq.md:73`).

**Client to server events.** `pushEvent`, `pushEventTo` with a reply callback, and any `phx-*` attribute in the component's DOM.

**Server to client events.** `push_event/3` is received with `handleEvent`. The user must call `removeHandleEvent` in `onCleanup`; the log-list example does not (`log-list.jsx:22-26`).

**Streams.** `calculate_streams_diff/2` emits, in order: a reset per stream on initial or dead renders, deletes, then inserts with optional limits (`lib/live_solidjs.ex:138-198`). Later renders are prefixed with a random `test` operation so the attribute always changes and `updated()` always fires (150). Two failures, both **Ran**:

- **Initial items are dropped.** `mounted()` calls `applyPatch(props, diff)` directly on the store proxy (`hooks.tsx:101`). Solid store proxies ignore writes outside a setter. With one item in the initial stream, zero rows rendered. The examples app misses this because its chat starts with `stream(:messages, [])` (`advanced_chat_live.ex:39`).
- **Without `socket={@socket}` the list is wiped on every render.** The render counts as "dead", so each update starts with `["replace","/items",[]]`. An unrelated assign change sent only that reset. The guide's own streams example omits `socket` (`guides/basic_usage.md:251`).

**Forms and validation.** `useLiveForm` keeps its own store, debounces change events and reconciles server data in an effect (`useLiveForm.tsx:434-438`). In practice the effect does not fire; see section 12.

**Uploads.** The hook creates a hidden `<form><input type="file"></form>` carrying the `data-phx-*` attributes that LiveView's upload code looks for, and appends it to `document.body` (`useLiveUpload.ts:62-133`). live_vue appends it to the hook element. The long comment at 98-129 shows the author was unsure it would work. **Ran** with SSR off: choose, upload, consume and cancel all worked with one upload config on the page.

**Navigation.** `Link` works for `patch` and `navigate` (**Ran**). There is no programmatic navigation in 0.0.1.

**Lazy loading.** Solid's `lazy` works, but the shipped Vite config writes unhashed chunk names and the chunk imports `./app.js` (`assets/copy/vite.config.js:48-53`). After `phx.digest`, the page loads `app-<hash>.js?vsn=d` while the lazy chunk loads `app.js`, so the app entry runs twice. **Ran**: `/lazy` logged `no hook found for custom element` and `Cannot read properties of undefined (reading '__attachView')`.

**Shared state.** None. Every component is a separate Solid root with its own provider.

**Error handling.**

| Failure | Result | Line |
|---|---|---|
| Vite SSR returns an error | `{:error, message}` is discarded with no log (**Ran**) | `ssr.ex:49-54`, `lib/live_solidjs.ex:87` |
| `:httpc` fails in any way other than a refused connection | `CaseClauseError` (inferred) | `ssr/vite_js.ex:25-43` |
| Node SSR throws | `NodeJS.call!` raises; only `NotConfigured` is rescued, so the page fails (inferred) | `lib/live_solidjs.ex:120-123` |
| Component throws in the browser | No error boundary | |

**Testing helpers.** Server side only. There is nothing for testing a Solid component against a fake LiveView.

**Installer and build tooling.** Vite only. Client build goes to `priv/static/assets`, and the SSR bundle to `priv/solidjs-components`.

**HMR.** Component HMR comes from `vite-plugin-solid`. The library's plugin handles `.ex` and `.heex` edits, mainly so Tailwind CSS refreshes (`vite-plugin.ts:62-101`).

**Production.** Needs Node at runtime for SSR (`live_solidjs_examples/Dockerfile:80-81`).

### Does it build as documented?

| Step | Result (**Ran**, Node 24, Vite 6.4) |
|---|---|
| `vite build` with the shipped `vite.config.js` | **Fails.** Node loads `vite-plugin.ts` directly, and `import { Connect, ModuleNode, Plugin } from "vite"` (`vite-plugin.ts:4`) is not marked `import type` |
| `npm run build` (`tsc && vite build`) | **Fails** at `tsc`. The template sets `noUnusedLocals`, and the library ships source with unused imports and three real type errors at `useLiveForm.tsx:356,359` |
| Examples app `build-server` with its lockfile | **Fails.** `vite-plugin-solid` 2.11.10 with plain `solid()` compiles SSR code in DOM mode: `"use" is not exported by solid-js/web/dist/server.js` |
| Same, with `vite-plugin-solid` 2.11.17 | Builds |

The examples app avoids the first failure by importing the plugin through a relative path (`live_solidjs_examples/assets/vite.config.js:7`). Consumers cannot do that.

---

## 6. What is excellent

| What | Why it is worth adopting | Where |
|---|---|---|
| Inner `phx-update="ignore"` div inside a patched outer div | LiveView keeps patching the data attributes while Solid owns its subtree. The upstreams put `ignore` on the hook element itself | `lib/live_solidjs.ex:81-90` |
| One root per element, updated through a store | Matches Solid's model: the component runs once and updates are fine-grained | `hooks.tsx:85-87` |
| Opt-in `Encoder` with a helpful error | Prevents leaking struct fields such as password hashes. The error prints the exact `@derive` to add | `encoder.ex:360-394` |
| Changeset-aware form encoding | Merges changes, params and data through nested embeds, and hides errors until the changeset has an action | `encoder.ex:171-313` |
| Streams as ordinary array props | `<For each={props.items}>` just works, and server memory stays flat | `lib/live_solidjs.ex:154-198` |
| `upsert` and `limit` patch operations | A small vocabulary that covers all `stream/4` options | `jsonPatch.ts:206-255` |
| Typed field paths | `form.field("items[0].name")` is checked and inferred | `useLiveForm.tsx:50-126` |
| String-interpolated attributes | LiveView sends a smaller diff than with a brace expression | `lib/live_solidjs.ex:84-86` |
| `get_solid/2` | Lets a LiveView test assert on props without a browser | `test.ex:76-101` |
| Pluggable SSR module with telemetry | A clean seam for other runtimes | `ssr.ex:33-47` |

All but the first two are inherited from live_vue or live_react, except that hiding errors until the changeset has an action is local (section 11).

---

## 7. What is weak

### Bugs, by severity

| # | Bug | Evidence | Status in 0.0.2 |
|---|---|---|---|
| W1 | SSR takeover throws or duplicates the component | **Ran**, section 12 | The client tree is now built inside `hydrate`, but `_$HY` is still undefined and the server still builds outside `renderToString` (`[0.0.2] server.tsx:62-65`) |
| W2 | Unset `ssr_module` still emits `data-ssr`, because `SSR.render` returns `%{html: ""}` instead of raising | `ssr.ex:38-39`, `lib/live_solidjs.ex:87`; **Ran** | same |
| W3 | Omitting `socket` breaks SSR takeover and wipes streams | `lib/live_solidjs.ex:24`; **Ran** | same |
| W4 | Initial stream items are dropped | `hooks.tsx:101`; **Ran** | fixed |
| W5 | Server validation errors never show | `useLiveForm.tsx:434`; **Ran** | **still broken**, on both the full-props and diff paths |
| W6 | Map props keep keys the server removed | `hooks.tsx:148`; **Ran** | still broken on the full-props path |
| W7 | Dispose does not run `onCleanup` or stop effects | `hooks.tsx:105-122`; **Ran** | fixed |
| W8 | Slots are corrupted for non-ASCII text | `hooks.tsx:56`; **Ran** | still broken |
| W9 | Slots never update | `hooks.tsx:125-161`; **Ran** | fixed, but every update rebuilds the slot DOM (`[0.0.2] hooks.tsx:293-298`) |
| W10 | A new array prop rebuilds every row | `hooks.tsx:148`; **Ran** | still broken |
| W11 | Published Vite plugin cannot be loaded by Node | `vite-plugin.ts:4`; **Ran** | file unchanged |
| W12 | Generated ids change inside comprehensions | `lib/live_solidjs.ex:128-134`; **Ran** | same counter |
| W13 | Props that stop being sent are never removed on the client | `hooks.tsx:146-150`; **Ran** | same on the full-props path |
| W14 | Two debug log calls on every render | `lib/live_solidjs.ex:28-29,51` | removed |
| W15 | Dev page loads `@solidjs-refresh`, a file that does not exist; it is live_react's preamble with the name replaced (inferred) | `reload.ex:34-40` | same |
| W16 | `Link` puts `navigate`, `patch` and `replace` attributes on the `<a>` | `link.tsx:29`; **Ran** | same |

W6 is visible in the repo's own demo. The flash component clears the flash after three seconds; the server then sent `{"flash":{}}` and the browser still showed "This is an info message" (**Ran**).

### Performance

- Any prop change re-encodes, resends and re-parses every prop (`lib/live_solidjs.ex:57,84`).
- Props are encoded a second time for SSR (117).
- SSR calls are synchronous: the rendering process waits for the Vite request or a Node pool worker.

### Awkward API

- `socket={@socket}` is boilerplate whose absence fails silently.
- Props are told apart from slots and streams by the shape of their value (103-109).
- `debounceInMiliseconds` is misspelled in the public API (`useLiveForm.tsx:136`).
- `inputAttrs()` sets `name` to the bare path (297), so a native submit or `phx-change` would not produce `form[field]` params. 0.0.2 changes this to `form[path]`, giving `f[owner.name]`, which Plug does not nest.
- `inputAttrs()` overrides an `id` written before the spread (298; **Ran**).
- Server values that arrive while a debounce is pending are dropped and not re-applied (429-431).
- `UploadConfig` types promise `max_file_size` and entry `name`/`type`/`size` (`useLiveUpload.ts:3-5,22`); the encoder sends none of them (`encoder.ex:470-479,489-498`).

### Documentation that does not match the code

| Claim | Reality |
|---|---|
| "Props can be efficiently diffed" (`guides/basic_usage.md:68`) | No diffing in 0.0.1 |
| `upload("documents", files(), callback)` (`guides/basic_usage.md:213`) | `upload` takes two arguments (`index.d.mts:20`) |
| Use `SSR.ViteJS` in production (`guides/configuration.md:45-49`) | That needs a running Vite dev server; the examples use `NodeJS` (`prod.exs:15`) |
| `ssr_filepath: "./static/server.mjs"` (`guides/configuration.md:28`) | The build writes `solidjs-components/server.js` (`assets/copy/package.json:7`) |
| Vite config with `middlewareMode: true` (`guides/installation.md:67-69`) | Not in the shipped template, and not meant for the `vite` CLI |
| Destructured props are reactive (`live_solidjs_examples/README.md:190-194`) | The main README says the opposite (`README.md:79-92`), and is right |
| Links to `guides/ssr.md`, `guides/development.md`, `IMPLEMENTATION_SUMMARY.md`, `GEMINI.md`, `MIGRATION_NOTES.md` | None of these files exist. `mix.exs:87` also lists `guides/ssr.md` as a docs page |
| `guides/configuration.md` is the English guide | It is written in Chinese |

### Issues and pain points

The repo has **no issues and no pull requests**, so there is no user feedback to mine. The upstream trackers show users hitting the same inherited problems:

| Upstream issue | Same problem here |
|---|---|
| [live_react #57](https://github.com/mrdotb/live_react/issues/57): SSR pages are re-rendered from scratch at join and hydration never runs | W1 |
| [live_vue #142](https://github.com/Valian/live_vue/issues/142) (open): unmount waits for an event that never fires for in-place re-renders | Late dispose |
| [live_vue #102](https://github.com/Valian/live_vue/issues/102): non-ASCII slot text | W8 |
| [live_vue #14](https://github.com/Valian/live_vue/issues/14) (open): no nested stateful components | `guides/faq.md:73` |
| [live_vue #160](https://github.com/Valian/live_vue/issues/160) (open): props diff uses the wrong old value when the prop is an expression | Applies to the 0.0.2 diffing, which also relies on `__changed__` |
| [live_react #24](https://github.com/mrdotb/live_react/issues/24) (open), [live_vue #158](https://github.com/Valian/live_vue/issues/158) (open): lazy loading | The digest problem |
| [live_react #50](https://github.com/mrdotb/live_react/issues/50) (open): options for global provider state | No shared state |

---

## 8. History and direction

| Date | Event |
|---|---|
| 2025-11-20 | 0.0.1 published to Hex |
| 2025-11-23 | `main` pushed as a single squashed commit |
| 2026-02-05 to 06 | 20 commits on `0.0.2` in about 16 hours, several titled only "1" |
| Since then | No activity |

Neither branch explains *why* in commit messages. The `0.0.2` planning documents do.

### What 0.0.2 adds

| Feature | Where | Verdict |
|---|---|---|
| Props diffing with `Jsonpatch`, driven by `__changed__` | `[0.0.2] lib/live_solidjs.ex:426-452` | Works for maps. Lists are replaced whole |
| `s-ssr`, `s-diff`, `s-once`, `s-debug` | `[0.0.2] lib/live_solidjs.ex:151-165` | Frees the prop namespace |
| `s-on:event={JS.push(...)}` becomes an `onEvent` prop | `[0.0.2] hooks.tsx:94-184` | Only `push` is honoured. `$event` templating supported |
| Named slots | `[0.0.2] slots.ex:10-21` | Passed as functions |
| `~SOLID` sigil | `[0.0.2] lib/live_solidjs.ex:243-260` | Writes a `.tsx` file at compile time, but the static component map never picks it up |
| `use LiveSolidJS.Components` | `[0.0.2] components.ex:29-58` | Generates snake_case functions; its docs show `<.Counter>` |
| `use LiveSolidJS.Component` with `prop` and `emit` | `[0.0.2] component.ex:1-261` | Validates the declaration and generates TypeScript. Nothing checks it at render time |
| `push_action/3` with `useLiveActions` | `[0.0.2] lib/live_solidjs.ex:33-58` | Thin wrapper over `push_event` |
| `useLiveEvent` | `[0.0.2] useLiveEvent.ts:23-38` | Subscribes and cleans up |
| `useLiveConnection` | `[0.0.2] useLiveConnection.ts:32-112` | Reads the context in `onMount`, where it is available |
| `useEventReply`, `useLiveNavigation` | `[0.0.2] useEventReply.ts:59-68`, `useLiveNavigation.ts:46-55` | **Broken from event handlers**, see below |
| Shared context | `[0.0.2] lib/live_solidjs.ex:161` | Read from the component's own assigns, so it must still be passed each time |
| `mix live_solidjs.gen` | `[0.0.2] lib/mix/tasks/live_solidjs.gen.ex` | Does not register the component |
| `liveSubmit` directive, client timeouts, validate on blur | `[0.0.2] useLiveForm.tsx` | |

### New bugs in 0.0.2 (all **Ran**)

- **`useEventReply` and `useLiveNavigation` never work from a click.** They call `useContext` lazily inside the handler, where Solid has no owner. A real click produced `LiveSolidJS context not available` and no push. The unit tests pass because they mock the context module.
- **Stream deletes remove the wrong row.** The path changed from `$$dom_id` to `$dom_id` (`[0.0.2] lib/live_solidjs.ex:381`), but the client still expects `$$`. The index becomes `NaN` and `splice(NaN, 1)` removes the first row.
- **A stale diff is applied again.** `data-props-diff` stays in the DOM, and `updated()` re-applies it on the next update that does not change props. A nested list went from `a,b` to `a,b,b`.

### Stated direction

`[0.0.2] LIVESOLIDJS_ROADMAP.md` puts core correctness first (forms, context, error recovery), then prop contracts with TypeScript generation, lifecycle and testing tools, and leaves agent features until last. `[0.0.2] UPGRADE_PROGRESS_SUMMARY.md` lists Playwright tests, an Igniter installer and a payload profiler as next.

---

## 9. Ideas for Gizzard

Ranked by how much each one removes the failures above.

1. **Make SSR takeover a tested contract, or do not ship it.** Needs: hydratable output on both sides, tree creation inside `renderToString` and `hydrate`, a unique `renderId` per component, the `_$HY` bootstrap emitted by the library, and a client path that recognises server HTML after the LiveView join. Prove it in a browser by checking that the server's DOM node is the *same* node afterwards.
2. **Never ask for `socket={@socket}`.** Forgetting it breaks both SSR takeover and streams here, with no warning. live_react 2.0.0 also had to fix a silent update failure caused by a missing `socket` (live_react `CHANGELOG.md:24`). If the connected state cannot be derived safely, make its absence a compile error.
3. **Use `reconcile` with a key for whole values, and patches for diffs.** `reconcile` is already imported in `hooks.tsx:3` and never used. It fixes stale keys and row rebuilding together.
4. **Diff props from the first release**, with a version or sequence marker so that a stale diff cannot be applied twice.
5. **Generate a function component per Solid component**, with real `attr` and `slot` declarations. This gives compile-time checks, editor completion and an API that agents can read. `[0.0.2]` has the pieces, but they are not connected to rendering.
6. **Use one schema for both sides.** Derive TypeScript props from Elixir declarations and enforce them at the call site. Ash resources and forms could feed the same generator.
7. **Capture the live context when a hook is set up.** Add a lint or test helper that rejects lazy `useContext`.
8. **Clean up subscriptions automatically.** `useLiveEvent` should register `onCleanup` itself.
9. **Dispose promptly** when a hook is destroyed outside navigation, and keep the deferral only for page transitions.
10. **Send slots as UTF-8 text or real DOM**, not `atob`. Consider moving LiveView-rendered nodes into Solid so nested hooks work.
11. **Ship compiled JS with real type declarations.** Raw source exposes users to their own `tsc` flags and to Node's loader.
12. **Hash chunks and use the Vite manifest**, so that lazy loading survives `phx.digest`.
13. **Fail loudly.** Unknown component, SSR error, missing setup: name the problem and the fix, as the encoder already does.
14. **Shared state across roots.** Offer one provider for the page, since users keep asking upstream.
15. **An installer that edits files**, plus a `doctor` task that checks the hook, layout, Vite config and SSR bundle.
16. **Test with a real LiveView in a real browser.** One Playwright pass over this examples app found most of the bugs in this report.

---

## 10. Feature-parity checklist

Everything a replacement must reproduce. **OK** works, **BUG** is the intended behaviour but is broken here, **GAP** is documented or typed but missing. Gizzard should meet the *intended* behaviour in each case. `ex/` stands for `live_solidjs_examples/`, `js/` for `assets/js/live_solidjs/`, and `web/` for `ex/lib/live_solidjs_examples_web/`.

### Component rendering

1. `<.solid name="X" />` mounts component `X` from a registered map. OK. `lib/live_solidjs.ex:22`, `js/hooks.tsx:79`
2. Any other attribute becomes a prop. OK. `lib/live_solidjs.ex:109`
3. Props can be spread from a map, `{@props}`. OK. `guides/basic_usage.md:42`
4. `id` sets the wrapper id. OK. `lib/live_solidjs.ex:82`
5. A readable unique id is generated when omitted. BUG in comprehensions. `lib/live_solidjs.ex:128-134`
6. The generated id is the same in the dead and connected renders. OK at top level. `lib/live_solidjs.ex:129`
7. `class` applies to the wrapper. OK. `lib/live_solidjs.ex:89`, `test/live_solidjs_test.exs:97`
8. Several components on one page. OK. `test/live_solidjs_test.exs:36-43`
9. Works in dead views from controllers. BUG when SSR is on. `web/controllers/page_controller.ex:8-22`
10. Works in LiveViews. OK without SSR. `web/live/counter.ex:7`
11. Works in a layout, with `socket={assigns[:socket]}`. OK. `web/components/layouts/app.html.heex:146`
12. Conditional rendering with `:if`. OK; dispose is late. `web/components/layouts/app.html.heex:146`
13. Works inside a LiveView form, sending native inputs with `phx-change`. OK (**Ran**). `web/live/hybrid_form.ex:8-19`
14. A missing component name raises. OK. `js/hooks.tsx:75-77`
15. An unknown component raises a clear error. OK on the server (`js/server.tsx:39-41`), BUG in the browser.
16. The Solid subtree is protected from LiveView patches. OK. `lib/live_solidjs.ex:90`

### Props and encoding

17. A server assign change updates the DOM without remounting. OK. `js/hooks.tsx:145-150`
18. Local signal state survives prop updates. OK. `ex/assets/solidjs-components/counter.jsx:9-43`
19. Only components with changed props are sent. OK. `lib/live_solidjs.ex:65-77`
20. Only changed keys are sent. GAP. `guides/basic_usage.md:68`
21. Removed map keys and removed props disappear. BUG. `js/hooks.tsx:146-150`
22. Plain maps and nested lists as props. OK. `web/controllers/page_html/simple_props.html.heex:1`
23. Structs must opt in through the encoder. OK. `lib/live_solidjs/encoder.ex:360`
24. `@derive` with no options, `only:` and `except:`. OK. `encoder.ex:402-431`
25. Invalid derive keys fail at compile time. OK. `encoder.ex:411-425`
26. `Protocol.derive/3` for structs you do not own. OK. `encoder.ex:53-57`
27. Custom `defimpl`. OK. `encoder.ex:59-69`
28. Dates and times as ISO 8601. OK. `encoder.ex:116-121`
29. `AsyncResult` as `ok`, `loading`, `failed`, `result`. OK. `encoder.ex:435-452`
30. HTML-safe JSON. OK. `lib/live_solidjs.ex:126`
31. `@flash` as a prop. OK; clearing it is a BUG. `web/components/layouts/app.html.heex:146`

### Events

32. `phx-click` with `value` inside a component. OK. `ex/assets/solidjs-components/counter.jsx:15-21`
33. Other `phx-*` attributes, including `phx-value-*`. OK. `guides/getting_started.md:164`
34. `pushEvent(event, payload)`. OK. `js/hooks.tsx:62`
35. `pushEvent` with a reply callback. OK. `js/index.d.mts:4-8`, `QUICK_START.md:375`
36. `pushEventTo(target, ...)`. OK. `js/hooks.tsx:63`
37. `handleEvent(event, callback)` returns a ref. OK. `js/hooks.tsx:64`, `ex/assets/solidjs-components/log-list.jsx:22-26`
38. `removeHandleEvent(ref)`. OK. `js/hooks.tsx:65`
39. `upload` and `uploadTo`. OK (inferred). `js/hooks.tsx:66-67`
40. All six available in nested components through context. OK. `js/context.tsx:25`
41. `useLiveSolidJS` outside the provider raises. OK. `js/context.tsx:27-29`
42. Sending `lv:clear-flash` from a component. OK on the server. `ex/assets/solidjs-components/flash-sonner.jsx:16`

### Streams

43. A `%LiveStream{}` assign becomes an array prop. OK. `lib/live_solidjs.ex:107`
44. The prop is `[]`, not undefined, before items arrive. OK. `lib/live_solidjs.ex:42-44`
45. Initial items render on mount. BUG. `js/hooks.tsx:101`
46. Insert at the end, at the start and at an index. OK. `lib/live_solidjs.ex:185-189`
47. Inserting an existing DOM id updates it in place. OK. `js/jsonPatch.ts:206-225`
48. `update_only`. OK. `lib/live_solidjs.ex:182-183`
49. Delete, and delete by DOM id. OK. `lib/live_solidjs.ex:165-167`
50. Deleting an absent id is ignored with a warning. OK. `js/jsonPatch.ts:97-100`
51. `reset: true`. OK. `lib/live_solidjs.ex:159-161`
52. Positive and negative `limit`. OK. `js/jsonPatch.ts:241-255,278-296`
53. Each item carries `__dom_id`. OK. `lib/live_solidjs.ex:179`
54. Unrelated updates keep the accumulated items. OK with `socket`, BUG without. `lib/live_solidjs.ex:24,38`
55. Several streams in one component. OK. `js/hooks.test.tsx:135-152`
56. Stream items are encoded with the protocol. OK. `lib/live_solidjs.ex:179`, `web/live/advanced_chat_live.ex:4-7`
57. PubSub-driven inserts reach all clients. OK (inferred). `web/live/advanced_chat_live.ex:53-65`
58. Items can animate in and out with `TransitionGroup`. OK (inferred). `ex/assets/solidjs-components/AdvancedChat.jsx:49-72`

### Slots

59. The inner block arrives as `props.children`. OK. `js/hooks.tsx:48-58`
60. Function components render inside a slot. OK. `web/live/slot.ex:7-12`
61. Slot HTML is included in SSR. OK. `js/server.tsx:15-23`
62. Slot content updates when assigns change. BUG. `js/hooks.tsx:125-161`
63. Non-ASCII slot text. BUG. `js/hooks.tsx:56`
64. A named slot raises a clear error. OK; 0.0.2 supports them. `lib/live_solidjs/slots.ex:16-17`
65. An empty slot gives an empty map. OK. `test/live_solidjs_test.exs:166-177`

### Navigation

66. `<Link href>` does a full load. OK. `js/link.tsx:15-19`
67. `<Link patch>` calls `handle_params` in the same process. OK (**Ran**). `js/link.tsx:21-25`
68. `<Link navigate>` moves within a live session. OK (**Ran**). `js/link.tsx:23`
69. `replace` replaces the history entry. OK. `js/link.tsx:24`
70. `navigate` wins over `patch`. OK. `js/link.test.tsx:80`
71. No target falls back to `#`. OK. `js/link.tsx:17,22`
72. Other attributes and children pass through. OK; also leaks `patch`, `navigate` and `replace`. `js/link.tsx:29-31`
73. `Link` can be used directly from HEEx with a slot as its text. OK without SSR. `web/live/link_usage.ex:58-85`

### Forms

74. `to_form` over a changeset encodes `name`, `values`, `errors`, `valid`. OK. `encoder.ex:123-133`
75. `to_form` over a map. OK. `encoder.ex:251-261`
76. Values prefer changes, then params, then data. OK. `encoder.ex:166-243`
77. Nested `embeds_one`, `embeds_many` and associations. OK. `encoder.ex:180-226`
78. Entries deleted from an embed list are omitted from values and errors. OK. `encoder.ex:210,288`
79. Unloaded associations raise with advice, or become nil with `nillify_not_loaded`. OK. `encoder.ex:134-158,191-194`
80. Errors are hidden until the changeset has an action. OK. `encoder.ex:307-313`
81. Error messages interpolate options, or go through Gettext with plurals. OK. `encoder.ex:325-341`
82. `useLiveForm` field state: value, errors, first error, valid, dirty, touched. OK. `js/useLiveForm.tsx:274-291`
83. Nested paths and array indexes. OK. `js/formUtils.ts:6-55`
84. `inputAttrs()` for text inputs, single checkboxes and checkbox groups. OK. `js/useLiveForm.tsx:295-345`
85. `aria-invalid` and `aria-describedby` with a `<id>-error` convention. OK. `js/useLiveForm.tsx:301-304`
86. Array fields: `add`, `remove`, `move`, `fields`. OK. `js/useLiveForm.tsx:392-412`
87. Debounced change events, 300 ms by default. OK. `js/useLiveForm.tsx:256-257`
88. No change events when `changeEvent` is not set. OK. `js/useLiveForm.tsx:238,251`
89. `prepareData` before sending. OK. `js/useLiveForm.tsx:240,454`
90. Server errors appear in the form. BUG. `js/useLiveForm.tsx:434-438`
91. Server values do not overwrite typing while a change is pending. OK. `js/useLiveForm.tsx:429-431`
92. `submit()` resolves with the server reply. OK. `js/useLiveForm.tsx:450-470`
93. A `{reset: true}` reply makes the current values the new baseline. OK. `js/useLiveForm.tsx:457-461`
94. `reset()` restores values and clears touched state and the submit count. OK (**Ran**). `js/useLiveForm.tsx:440-448`
95. `isValidating` and `submitCount`. OK. `js/useLiveForm.tsx:476-477`
96. `LiveFormProvider` with `useField` and `useArrayField`. GAP: the hooks are not exported. `js/index.ts:4`
97. Typed paths. OK. `js/useLiveForm.tsx:50-126`

### Uploads

98. `@uploads.name` encodes to config, entries and errors. OK. `encoder.ex:456-502`
99. Errors are attached to their entry and also listed on the config. OK. `encoder.ex:458-468`
100. `showFilePicker()`. OK. `js/useLiveUpload.ts:174-179`
101. `addFiles()` from an array or a `DataTransfer`. OK (inferred). `js/useLiveUpload.ts:181-197`
102. Drag and drop, with `phx-drop-target`. OK (inferred). `ex/assets/solidjs-components/file-upload.jsx:17-26,66`
103. Manual `submit()`. OK (**Ran**). `js/useLiveUpload.ts:199-204`
104. Automatic upload from the server config. OK (inferred). `js/useLiveUpload.ts:89-91`
105. `accept` and multiple selection from the config. OK. `js/useLiveUpload.ts:84-96`
106. `cancel(ref)` and cancel all, through a `cancel-upload` event. OK (**Ran** for all). `js/useLiveUpload.ts:206-214`
107. `clear()`, average `progress`, `valid`. OK. `js/useLiveUpload.ts:162-172,216-221`
108. The hidden input is removed on cleanup. BUG (**Ran**), because cleanup never runs. `js/useLiveUpload.ts:149-155`

### SSR

109. The first response contains the component's HTML. OK (**Ran**). `lib/live_solidjs.ex:114-124`
110. SSR runs on the dead render only. OK with `socket`, BUG without. `lib/live_solidjs.ex:25`
111. Global default and per-component override. OK. `lib/live_solidjs.ex:17,25`
112. Client takeover without flicker or duplication. BUG. `js/hooks.tsx:118-122`
113. Development SSR through Vite without a build. OK (inferred). `lib/live_solidjs/ssr/vite_js.ex:20`
114. Production SSR through a Node pool. OK (**Ran**). `lib/live_solidjs/ssr/node_js.ex:12`
115. Custom SSR module. OK. `lib/live_solidjs/ssr.ex:13-15`
116. Telemetry span with component metadata. OK. `ssr.ex:45`, `ex/lib/live_solidjs_examples/telemetry.ex`
117. Hook methods are safe no-ops during SSR. OK. `js/server.tsx:25-34`
118. A missing Node setup gives instructions and falls back to client rendering. Partial: the message is discarded. `ssr/node_js.ex:23-39`, `lib/live_solidjs.ex:120-123`

### Tooling

119. Vite dev tags in development, digested assets in production. OK. `lib/live_solidjs/reload.ex:32-49`
120. Component hot reload. OK (inferred). `ex/assets/vite.config.js:17`
121. Editing `.ex` or `.heex` refreshes Tailwind CSS. OK (inferred). `js/vite-plugin.ts:62-101`
122. Vite exits when Phoenix exits. OK (inferred). `js/vite-plugin.ts:103-106`
123. Setup task that does not overwrite files. OK. `lib/mix/tasks/setup.ex:19-25`
124. TypeScript components. OK. `ex/assets/solidjs-components/typescript.tsx`
125. Importing `LiveProps` as a type. BUG in the examples: TS2305 (**Ran**). `ex/assets/solidjs-components/typescript.tsx:1`
126. Lazy components with `Suspense`. BUG after digest. `ex/assets/solidjs-components/lazy.jsx`
127. Third-party Solid libraries, such as i18n and highlighting. OK without SSR (**Ran** for i18n). `ex/assets/solidjs-components/switch-language.jsx`
128. Docker and Fly deployment with Node in the runtime image. OK (inferred). `ex/Dockerfile`, `ex/fly.toml`
129. Windows watcher configuration. OK (inferred). `ex/config/dev.exs:20`

### Testing

130. `get_solid(view_or_html)` returns props, name, id, slots, ssr and class. OK. `lib/live_solidjs/test.ex:76-101`
131. Select by `name:` or `id:`; an unknown one lists what is available. OK. `test.ex:110-136`
132. An invalid option raises `ArgumentError`. OK. `test.ex:125-126`
133. `handlers` in the result. GAP. `test.ex:36,55`

### Additional items if 0.0.2 is the target

134. Props diffing, on by default and switchable per component. `[0.0.2] lib/live_solidjs.ex:197-202`
135. Send-once props, `s-once`. `[0.0.2] lib/live_solidjs.ex:262-299`
136. `s-on:event` handlers from HEEx, with `$event` templating. `[0.0.2] hooks.tsx:94-184`
137. Named slots as functions. `[0.0.2] slots.ex:10-21`
138. `~SOLID` inline components. `[0.0.2] lib/live_solidjs.ex:243`
139. Generated function components. `[0.0.2] components.ex:29`
140. `prop`/`emit` schema and `to_typescript/2`. `[0.0.2] component.ex:32-44,201`
141. `push_action/3` and `useLiveActions`. `[0.0.2] lib/live_solidjs.ex:33`
142. `useLiveEvent`. `[0.0.2] useLiveEvent.ts:23`
143. `useEventReply` with loading, cancel and a transform. `[0.0.2] useEventReply.ts:50`
144. `useLiveNavigation`, `patch` and `navigate`. `[0.0.2] useLiveNavigation.ts:42`
145. `useLiveConnection`. `[0.0.2] useLiveConnection.ts:32`
146. Shared context. `[0.0.2] lib/live_solidjs.ex:161`
147. `el` and `liveSocket` in the context. `[0.0.2] hooks.tsx:86-87`
148. `s-debug` client logging. `[0.0.2] hooks.tsx:189,207-211`
149. SSR preload links from the Vite manifest. `[0.0.2] server.tsx:43-130`
150. `mix live_solidjs.gen`. `[0.0.2] lib/mix/tasks/live_solidjs.gen.ex`

---

## 11. Lineage analysis

The README credits live_vue, live_svelte and live_react as "inspired by" (`README.md:130-136`). The code shows direct derivation. The examples README says the app "was migrated from `live_react_examples`" (`live_solidjs_examples/README.md:7`), and `fly.toml:1` still says "generated for live-react-examples".

**Method.** Library names were normalised (`react`, `vue`, `solidjs` to one token), whitespace, quotes and semicolons ignored, and matching line blocks counted. The figure is the share of the live_solidjs file found in the upstream file. Upstream versions compared: live_react 1.0.0, 1.0.1, 1.1.0 and HEAD; live_vue 0.5.7 to 1.0.0, HEAD, and the live_vue commit current when 0.0.1 was published (`ae7d5bd`, 2025-10-22). Figures below 100% for ports to Solid understate the copying, because renamed calls count as different.

| File | Best source | Match | Reading |
|---|---|---|---|
| `lib/live_solidjs/slots.ex`, `reload.ex`, `ssr/node_js.ex` | live_react 1.1.0 | 100% | Copied and renamed |
| `lib/live_solidjs/ssr.ex`, `lib/mix/tasks/setup.ex` | live_react 1.1.0 | 100% | Copied; setup is also in live_vue 0.5.7 |
| `lib/live_solidjs/ssr/vite_js.ex` | live_react HEAD | 100% | Copied |
| `lib/live_solidjs/test.ex` | live_react 1.1.0 | 97% | Copied |
| `test/live_solidjs_test.exs` | live_react | 100% | Copied; the rename broke one assertion |
| `assets/copy/*` | live_react 1.1.0 | 98-100% | Copied, except `link-example.jsx` (76%) and `simple.jsx` (67%) |
| `lib/live_solidjs/encoder.ex` | live_vue `ae7d5bd` | 95% | Copied; hiding errors until there is an action is a local change |
| `lib/live_solidjs.ex` | live_react 1.1.0 (49%) and live_vue `ae7d5bd` (51%) | 77% combined | live_react's component with live_vue's streams grafted on |
| `js/jsonPatch.ts` | live_vue `ae7d5bd` | 100% | Copied; the header says so (`jsonPatch.ts:3`) |
| `js/vite-plugin.ts` | live_vue 88%, live_react 66% | 96% combined | Typed variant of both |
| `js/useLiveForm.tsx` | live_vue `ae7d5bd` | 61% | Types copied, reactivity rewritten |
| `js/formUtils.ts` | live_vue `utils.ts` | 59% | Path helpers, `debounce`, `deepEqual` and `sanitizeId` carried over; clone and store helpers adapted |
| `js/jsonPatch.test.ts`, `useLiveForm.test.tsx` | live_vue | 75%, 56% | Reduced ports |
| `js/index.d.mts` | live_react 1.1.0 | 79% | Copied |
| `js/link.tsx` | live_react 1.1.0 | 60% | Port |
| `js/useLiveUpload.ts` | live_vue `use.ts` | 33% | Close port: same attributes, order and comments, rewritten with Solid primitives |
| `js/hooks.tsx` | live_react 30%, live_vue 10% | 36% combined | Mostly original |
| `js/server.tsx`, `context.tsx`, `utils.tsx` | live_react | 24-30% | Small ports |
| Examples app | live_react 1.1.0 `live_react_examples` | by file name | Same set of demos, plus chat, form, upload and language |

**Original, Solid-specific work**

- The store-based hook: one `createStore`, per-key updates, stream key tracking (`hooks.tsx:84-159`).
- The inner ignored div (`lib/live_solidjs.ex:90`).
- The Solid version of `useLiveForm`: stores, memos and an effect in place of Vue refs.
- Four example demos and the bilingual guides.

**What the grafting lost.** live_vue at `ae7d5bd` had props diffing, `v-on:` handlers, shared props, a sigil, logging of SSR errors and preload link output. live_solidjs took streams and the encoder but none of those. Several gaps in section 7 are features that were present in the source it copied from. 0.0.2 re-adds most of them.

**Licensing note.** All three projects are MIT, which requires keeping the copyright notice. `jsonPatch.ts` keeps its notice. The files copied from live_react and live_vue carry none.

---

## 12. SolidJS correctness review

### 12.1 The tree is created outside its root (0.0.1)

```tsx
const tree = getComponentTree(this._Component!, props, hookMethods, getChildren(this)); // hooks.tsx:105
this._dispose = render(() => tree, renderTarget);                                       // hooks.tsx:121
```

In React, `tree` would be an inert description. In Solid, JSX *runs* the component. All signals, memos and effects are therefore created before `render()` makes a root, and nothing owns them. **Ran**: after disposal, `onCleanup` had run 0 times and an effect still ran when the props store changed. The effects:

- Timers, subscriptions and `handleEvent` listeners leak on each navigation.
- `useLiveUpload` never removes its hidden file input.
- Solid's own warning, "computations created outside a `createRoot` or `render` will never be disposed", fills the library's test output.

0.0.2 fixes this with `render(createTree, ...)` (`[0.0.2] hooks.tsx:265-275`).

### 12.2 Hydration cannot work

Four independent faults, each enough on its own:

| Fault | Where |
|---|---|
| `hydrate()` starts by reading `globalThis._$HY.done`. Solid expects `HydrationScript` or `generateHydrationScript` to define `_$HY`; nothing in either branch does | `solid-js/web` 1.9.10 `hydrate$1`; searched both branches |
| The server builds the tree before calling `renderToString`, so there is no hydration context and no `data-hk` keys | `server.tsx:44-47`; **Ran**: no keys even with `solid({ ssr: true })` |
| The shipped Vite config uses plain `solid()`, which does not produce hydratable output | `assets/copy/vite.config.js:16` |
| After a LiveView join, the live render has no `data-ssr`, so the client calls `render()`, which appends next to the existing server HTML | `lib/live_solidjs.ex:25,87`, `hooks.tsx:118-122` |

Results in Chromium with the examples app (**Ran**):

| Page | Result |
|---|---|
| `/simple`, `/simple-props`, `/lazy` (dead views) | `Cannot read properties of undefined (reading 'done')`; the server HTML stays, inert |
| `/file-upload`, `/hybrid-form`, `/switch-language` (LiveViews without `socket`) | Same error; only the inert server HTML is shown, which for `/switch-language` is blank |
| `/live-counter`, `/context`, `/ssr`, `/slot`, `/log-list`, `/link-demo`, `/link-usage` (LiveViews with `socket`) | Two copies. Clicking `+` in the counter gave `10` and `11` |

With a temporary `_$HY` shim, the dead-view pages stopped throwing, but the server's nodes were discarded and rebuilt.

Separate roots also need distinct `renderId` values, or their hydration keys collide. Neither side passes one.

### 12.3 Store writes that merge or do nothing

- **Merge instead of replace.** `setProps(key, object)` shallow-merges when both old and new values are objects (`hooks.tsx:148`). Removed keys persist.
- **Writes to a read-only proxy.** `applyPatch(props, ...)` at mount is ignored (`hooks.tsx:101`). In `updated()` the same call is correctly wrapped in `produce` (155).
- **Identity churn.** Arrays are replaced with freshly parsed objects, so `<For>`, which keys by reference, recreates every row. **Ran**: an unchanged first row got a new DOM node. Focus, scroll and local state inside rows are lost.

`reconcile(value, { key: "id" })` addresses all but the second.

### 12.4 `useLiveForm` tracks the wrong thing

```tsx
createEffect(on(formProp, (newForm) => { ... }, { defer: true })); // useLiveForm.tsx:434
```

`formProp` is `() => props.form`. Because of 12.3, the hook merges into the existing `form` object, so the reference never changes. The effect tracks only that reference and does not run again. **Ran** at three levels:

- Unit: errors sent through the hook, none shown. With a signal holding a whole new form object, they were shown.
- Browser: the server sent errors for `name`, `owner` and `description`; the form displayed none.
- 0.0.2, using a props patch: still none.

The library's own form tests pass because they use a signal and mock the context (`useLiveForm.test.tsx:6-8,61-66`).

### 12.5 Context across roots

Each hook instance is its own root with its own provider (`utils.tsx:12`). Context cannot cross from one `<.solid>` to another, and there is no shared-owner option. Within a root, context works, provided it is read during setup. 0.0.2's lazy lookups break that rule (section 8).

The provider passes a plain object built once (`context.tsx:12-19`). That is fine for stable functions, but new reactive members would need getters.

### 12.6 Destructured props

The library code avoids destructuring. The docs warn against it well (`README.md:79-92`), but the examples break the rule:

| File | Effect |
|---|---|
| `delay-slider.tsx:27-35` | The server's `value` is read once; later changes are ignored |
| `ui/dual-range-slider.tsx:27` | `const [minVal, maxVal] = local.value` freezes both values; moving one handle reports the other's original value |
| `link-example.jsx:3` | `currentPath` never updates |
| `slot.tsx:3`, `github-code.jsx:15` | Harmless today because the values are static |
| `live_solidjs_examples/README.md:124,155,191` | Teaches the mistake |

Users arriving from React will do the same. An ESLint rule such as `solid/no-destructure` in the template would catch it.

### 12.7 Smaller points

- `children` is `[]` when empty in the browser but `null` on the server (`hooks.tsx:52`, `server.tsx:17`), which would be another mismatch once hydration worked.
- Slot children are passed as a function wrapping `innerHTML`, so `children()` helpers see a div, not the content.
- `useLiveUpload` reads `ref`, `accept` and `max_entries` once at mount (`useLiveUpload.ts:62-96`). A changed upload ref is not picked up.
- `handleEvent` has no automatic cleanup, and the guide registers it in the component body without mentioning removal (`guides/basic_usage.md:101-103`).
- `renderToString` is synchronous, so `lazy` components and resources render fallbacks unless already loaded.

---

## 13. Test suite: what passes, and what it covers

**Method.** The clone was not modified. It was copied to `/tmp/gizzard-audit/solid`, with dependencies installed there. Elixir 1.18.6 on OTP 28 (CI uses 1.18.1), Node 24.

| Suite | Result |
|---|---|
| `mix test` | **13 tests, 1 failure** |
| `vitest run` | **93 passed**, 5 files |
| Examples app `mix test` | **5 tests, 1 failure** |
| `mix format --check-formatted` (a CI step) | **Fails** on `lib/live_solidjs.ex` |
| `mix compile --warnings-as-errors` | Passes |
| 0.0.2 `mix test` | 12 doctests and 27 tests, 0 failures |
| 0.0.2 `vitest run` | 122 passed |

The two failures:

- `test/live_solidjs_test.exs:137` expects "...passed as solidjs children."; the code says "SolidJS children." (`slots.ex:17`).
- The examples' `page_controller_test.exs:4` expects the Phoenix welcome page; `/` redirects to `/simple`.

So CI would have been red on this commit in at least two steps.

### What is covered

| File | Tests | Actually checks |
|---|---|---|
| `jsonPatch.test.ts` | 38 | Thorough, but on plain objects, never on a Solid store |
| `link.test.tsx` | 20 | Rendered attributes |
| `useLiveForm.test.tsx` | 16 | Initial state, edits, reset, arrays, submit. Not server updates or debounce |
| `hooks.test.tsx` | 13 | Mostly "does not throw" and private fields such as `_props`. Does not check the DOM |
| `utils.test.tsx` | 6 | Mostly `toBeDefined()`, with the provider mocked out |
| `live_solidjs_test.exs` | 13 | Dead rendering, slots, the test helper |

### Tests that hid the bugs

- **Hydration.** `hooks.test.tsx:173-201` wraps the mount in `try/catch` and accepts any `TypeError` containing "done". That is the exact error users get.
- **Initial streams.** `hooks.test.tsx:111-133` only checks that nothing throws and that the key was tracked. Its comment says "We can't easily test the actual value without rendering the component".
- **0.0.2 hooks.** `useEventReply.test.tsx:4` and `useLiveNavigation.test.tsx:4` mock `./context`, which hides the missing owner.

### Not covered at all in 0.0.1

Streams on the server, the encoder and form encoding, all SSR modules, `Reload`, the setup task, `useLiveUpload`, `server.tsx`, the Vite plugin, `context.tsx`, connected LiveView updates, and any browser test.

### How the "Ran" results were obtained

- **Unit probes**: extra Vitest files mounting real components through `getHooks`, plus an ExUnit file using `live_isolated` with `render_hook`.
- **Browser**: the examples app built and run in production mode with Node SSR, driven by headless Chromium through Playwright, once with SSR on and once with `ssr: false`.
- **Changes needed to make the examples app run**: `tsc` was skipped because it fails, and `vite-plugin-solid` and `solid-js` were upgraded from 2.11.10 and 1.9.10 to 2.11.17 and 1.9.21, because the locked versions cannot build the SSR bundle.

---

## 14. Not verified

- Development mode with the Vite dev server, HMR and `/ssr_render`. Only production mode was run. The plugin code was read.
- Whether the Vite plugin loads on Node versions other than 24, or under Bun.
- LiveView 1.1 and later, including whether keyed comprehensions change the generated-id problem. Everything ran on 1.0.17 and 1.0.18.
- Reconnect behaviour. Read from code only.
- Multiple uploads on one page, drag and drop, and auto-upload.
- The 0.0.2 examples app in a browser. Its library code was tested with unit probes only.
- Why 0.0.2 was never released. Nothing in the repo says.
