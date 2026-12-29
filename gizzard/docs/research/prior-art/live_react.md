# Prior art: mrdotb/live_react

Audited at `32b2bf3b711caf5d0e7601dd1de748c1e6f7310b` (2026-09-01, version 2.0.0). Bare paths such as `lib/live_react.ex:76` are relative to that commit. Phoenix LiveView client and engine citations are pinned to tag `v1.2.15`.

How each claim was checked:

| Label | Meaning |
|---|---|
| (none) | Read directly in the cited file |
| **RUN** | I executed the pinned source in memory and saw the result. Elixir 1.20.5, LiveView 1.2.15 or 1.2.11, jsonpatch 2.3.1, React 19.2.3 |
| **LIVE** | I fetched it from the maintainer's deployed demo, `live-react.mrdotb.com` |
| **DERIVED** | Follows from the cited source, but I did not observe it running |
| **UNVERIFIED** | Not confirmed |

I did not have a browser, so nothing here was observed in one. Section 7.6 lists what that leaves open.

---

## 1. Snapshot

| Item | Value |
|---|---|
| Repo | https://github.com/mrdotb/live_react, 270 stars, 23 forks, created 2024-06-24 |
| Pinned SHA | `32b2bf3b711caf5d0e7601dd1de748c1e6f7310b`, also upstream HEAD on the day of the audit |
| Version | 2.0.0 (`mix.exs:5`), released 2026-09-01. `package.json:3` still says `0.1.0` |
| Last activity | 2026-09-01. Before the July 2026 diffing work, 1.1.0 (2025-06-22) had stood for over a year |
| Maintainer | One: Baptiste Chaleil, `mrdotb` (`mix.exs:57`), 76 commits. No other contributor has more than 2 |
| Hex downloads | 119,344 total, 3,311 in the last week ([hex.pm API](https://hex.pm/api/packages/live_react)) |
| Library size | 1,389 lines of Elixir in `lib/`, 770 lines of non-test JS in `assets/js/live_react/` |
| Licence | MIT |
| Examples | Moved to [mrdotb/live_react_examples](https://github.com/mrdotb/live_react_examples) in 2.0.0. I read it at `e571b7b9` |

### Dependencies

| Elixir (`mix.exs:37-53`) | Requirement | Note |
|---|---|---|
| jason | `~> 1.2` | |
| jsonpatch | `~> 2.3` | New in 2.0. Lock resolves 2.3.1 |
| phoenix | `>= 1.7.0` | |
| phoenix_html | `>= 3.3.1` | |
| phoenix_live_view | `>= 0.18.0` | Too loose. See 7.4 |
| telemetry | `~> 0.4 or ~> 1.0` | |
| nodejs, floki, ecto, phoenix_ecto | optional | Production SSR, test helper, changeset forms |
| elixir | `~> 1.16` | CI runs only 1.20.4 on OTP 28 (`.github/workflows/tests.yml:22-23`) |

The JS side declares only devDependencies: react and react-dom `^19.1.0`, vitest `^3.2.4`, jsdom, prettier (`package.json:26-32`). There are no `peerDependencies`, so nothing states which React versions are supported.

The JS is not published to npm. It ships inside the Hex package and the app installs it as `"live_react": "file:../deps/live_react"` (`assets/copy/package.json:19`).

### Test shape

- 71 ExUnit tests in 10 files and 37 vitest cases in 3 files.
- CI runs `mix test` only (`.github/workflows/tests.yml:60-61`). **The 37 JS tests never run in CI**, although they cover the diff applier and hook lifecycle.
- Hook tests mock `react-dom/client` and the element (`assets/js/live_react/hooks.test.js:4-12`, `assets/js/live_react/tests/helpers.js:5-30`). No test mounts a real React tree.
- No test connects a LiveView, uses a browser, or exercises real SSR, hydration, `destroyed()`, `Link`, the Vite plugin, or the setup task.
- `test/live_react_change_tracking_test.exs:16-23` has the best idea in the suite: ask the `Rendered` struct which dynamics LiveView would actually send. The other diff tests read the final HTML, where every attribute is always present.

---

## 2. Feature inventory

| Feature | Elixir | JS | How it works | Maturity |
|---|---|---|---|---|
| `<.react>` component | `lib/live_react.ex:76-96` | `hooks.js:79-138` | Renders one `div` with `phx-update="ignore"`, a hook, and state in `data-*` | solid |
| Full props snapshot | `live_react.ex:85`, `patch.ex:62-68` | `hooks.js:16-19`, `compactPatch.js:102-110` | Encoder, then JSON with `"` swapped for `^` | solid |
| Props diffing | `live_react.ex:179-201` | `hooks.js:55-61`, `jsonPatch.js:254-269` | `Jsonpatch.diff/3` against the value in `__changed__`, sent as compact ops | **broken** for derived props and `{@spread}` (7.1) |
| Opt out of diffing | `live_react.ex:39,117` | `hooks.js:56-60` | `diff={false}` or `enable_props_diff: false` | solid |
| Streams as arrays | `live_react.ex:208-261` | `hooks.js:48-53`, `jsonPatch.js:128-155` | Stream inserts and deletes become `upsert`/`remove`/`limit` | solid once mounted. Missing during SSR |
| Struct encoder protocol | `encoder.ex:1-178` | n/a | Structs must derive or implement it, else raise | solid |
| Form encoding | `encoder.ex:245-400` | none | `%{name, values, errors, valid}` | partial: Ecto works, **AshPhoenix raises** (5.8) |
| `useLiveForm` | n/a | none | On the roadmap (`README.md:60-65`) | missing |
| AsyncResult encoding | `encoder.ex:180-196` | n/a | `%{ok, loading, failed, result}` | solid |
| Upload encoding | `encoder.ex:198-243` | `hooks.js:43-44` | Encodes config, passes `upload`/`uploadTo` | partial: no hook, no docs on the required file input |
| Default slot | `slots.ex:7-20` | `hooks.js:21-33` | HTML string, base64, `dangerouslySetInnerHTML` | partial: **garbles non-ASCII text** (7.2) |
| Named slots | `slots.ex:16-17` | n/a | Raises | unsupported by design |
| Client to server events | n/a | `hooks.js:35-46` | Hook methods passed as props | solid |
| `useLiveReact` | n/a | `context.jsx:13-15` | Context holding the same six functions | solid, per root only |
| `Link` | n/a | `link.jsx:12-39` | Emits an anchor with LiveView's `data-phx-link` | solid |
| Development SSR | `ssr/vite_js.ex:20-44` | `vite-plugin.js:73-102` | POST to the Vite dev server | partial: any error crashes the page (7.3) |
| Production SSR | `ssr/node_js.ex:12-40` | `server.mjs:17-29` | `NodeJS.call!` into `renderToString` | partial: **2.0's shipped build config is broken for releases** (7.3) |
| Hydration | `live_react.ex:89` | `hooks.js:92-100` | `hydrateRoot` if `data-ssr` is present | works in dead views. In LiveViews it depends on whether `socket` was passed (5.5) |
| Lazy loading | n/a | none | `React.lazy` in user code. README lists it as a feature (`README.md:21`) | works, but duplicates the app bundle (5.12) |
| Test helper | `test.ex:94-122` | n/a | Parses the wrapper `div` with Floki | solid code, stale docs |
| Setup task | `lib/mix/tasks/setup.ex:10-27` | `assets/copy/` | Copies files that do not exist yet | partial: 14 documented manual steps |
| Dev asset tags | `reload.ex:14-50` | n/a | Vite client and React refresh preamble | solid |

---

## 3. Developer API, Elixir side

### 3.1 `LiveReact.react/1`

```heex
<.react name="Counter" count={@count} socket={@socket} />
<.react name="Chart" data={@points} ssr={false} class="h-64" />
<.react name="Messages" messages={@streams.messages} />
<.react name="Card" title={@title}><p>HEEx children</p></.react>
```

Reserved assigns are documented at `lib/live_react.ex:44-60` and enforced in `normalize_key/2` (`:275-277`). Everything else is a prop.

| Assign | Default | Behaviour |
|---|---|---|
| `name` | none | Registry key. "Required" in the docs, but no `attr` declares it, so there is **no compile-time check** |
| `id` | `"#{name}-#{n}"` | `n` comes from a process-dictionary counter (`:300-306`) |
| `ssr` | `config :live_react, :ssr` or `true` | Read at compile time (`:38`) |
| `diff` | `config :live_react, :enable_props_diff` or `true` | Read at compile time (`:39`) |
| `class` | `nil` | On the wrapper. Later changes are ignored by the browser (7.4) |
| `socket` | none | Documented as optional, "only used to decide whether the very first render is dead" (`:55`). It also decides whether SSR runs twice and whether hydration happens (5.5) |

Consequences of this shape:

- `react/1` has no `attr` or `slot` declarations, so HEEx cannot check anything. A typo in `name` is caught neither by the Elixir compiler nor by the hook (7.3).
- A React component cannot receive props called `id`, `name`, `class`, `ssr`, `diff` or `socket`. `name` and `id` are common.
- The six hook functions are spread *after* user props (`hooks.js:36-45`), so a user prop called `upload` is silently replaced.

### 3.2 `LiveReact.Encoder` (`lib/live_react/encoder.ex`)

```elixir
@derive {LiveReact.Encoder, except: [:password_hash]}
defstruct [:id, :name, :email, :password_hash]

Protocol.derive(LiveReact.Encoder, SomeLibrary.Struct, only: [:id, :label])
```

- A protocol with `encode/2`. It returns maps, not JSON strings, so results can be diffed (`:1-57`).
- `@derive` accepts `:only` and `:except` and validates field names at compile time (`:148-177`).
- `Any` raises for underived structs with a three-option fix in the message (`:110-144`). This is the best error message in the library.
- Built in: integers, floats, binaries, atoms, lists, maps, the four date/time structs, `AsyncResult`, `UploadConfig`, `UploadEntry`, `Phoenix.HTML.Form`.

Sharp edges, all **RUN**:

| Value | Result |
|---|---|
| Ecto schema with plain `@derive LiveReact.Encoder` | raises for `Ecto.Schema.Metadata`, since `__meta__` counts as a field. Not mentioned in the upgrade guide |
| Same schema with `except: [:__meta__]` and an unloaded association | raises for `Ecto.Association.NotLoaded`. A `nilify_not_loaded` option exists (`:306,313`) but only inside forms, and `react/1` always passes `[]`, so it is unreachable |
| `Decimal` | raises, no implementation |
| Tuple | passes the encoder unchanged (`:146`), then fails later in Jason with a less useful message |

### 3.3 `LiveReact.Patch` (`lib/live_react/patch.ex`)

`serialize/1`, `deserialize/1`, `encode_object/1`. Public because the test helper and docs use it. Apart from the module name and two formatting-level lines it is a verbatim port of `LiveVue.Patch`. I confirmed this with `diff` against live_vue `b379935`.

### 3.4 SSR modules

| Module | Role |
|---|---|
| `LiveReact.SSR` (`ssr.ex:31-47`) | Behaviour `render(name, props, slots)`. Telemetry span `[:live_react, :ssr]` with component, props and slots as metadata |
| `LiveReact.SSR.ViteJS` (`ssr/vite_js.ex`) | Development. `:httpc` POST to `#{vite_host}/ssr_render` |
| `LiveReact.SSR.NodeJS` (`ssr/node_js.ex`) | Production. Calls `render` in `./react-components/server.js` |

`parse_render_body/1` splits on `<!-- preload -->` into `preloadLinks` (`ssr.ex:49-54`). Nothing reads `preloadLinks`, and `server.mjs` never emits the marker. It is dead code inherited from a sibling library.

### 3.5 `LiveReact.Reload.vite_assets/1`

```heex
<LiveReact.Reload.vite_assets assets={["/js/app.js", "/css/app.css"]}>
  <link phx-track-static rel="stylesheet" href={~p"/assets/app.css"} />
  <script type="module" phx-track-static src={~p"/assets/app.js"}></script>
</LiveReact.Reload.vite_assets>
```

With `:vite_host` set it emits the React refresh preamble, the Vite client and the asset tags. Otherwise it renders the inner block (`reload.ex:33-48`). It accepts `.js`, `.ts` and `.css` entries, and silently drops `.jsx` and `.tsx` (`reload.ex:21-28`).

### 3.6 `LiveReact.Test.get_react/2`

```elixir
{:ok, view, _html} = live(conn, "/")
react = LiveReact.Test.get_react(view, name: "Counter")
assert react.props["count"] == 1
```

Returns `props`, `component`, `id`, `slots`, `ssr`, `use_diff`, `class`, `props_diff`, `streams_diff` (`test.ex:108-118`). Lookup failures list the available components (`:131-148`).

The docs are copied from live_vue and wrong: they describe `:handlers`, `v-on:*` and `v-component` (`test.ex:20,35-36,70-73`), none of which exist here. The maintainer's own design spec notes this and defers it (`docs/superpowers/specs/2026-07-13-props-diff-and-streams-design.md:162-167`).

With diffing on, tests cannot simply assert current props after an update. The documented workaround is `enable_props_diff: false` in test config (`test.ex:44-58`), which means tests skip the code path that production uses.

### 3.7 Mix task and config

| Item | Notes |
|---|---|
| `mix live_react.setup` | Copies `assets/copy/**`, skipping existing files (`setup.ex:10-27`). Splits the source path on the first occurrence of `"copy"` (`:16`), so a project under a directory containing "copy" gets wrong destinations (DERIVED). Never edits `mix.exs`, config, layouts or `app.js` |
| `:ssr`, `:enable_props_diff` | Compile time. Changing them needs `mix deps.compile live_react --force` (`guides/props-diffing.md:40-41`) |
| `:ssr_module`, `:ssr_filepath`, `:vite_host` | Runtime (`ssr.ex:35`, `node_js.ex:13`, `vite_js.ex:50`) |

There are no macros, sigils, or `use LiveReact`. That is a deliberate contrast with live_vue's `~VUE` and `use LiveVue`.

---

## 4. Developer API, JS side

### 4.1 Exports

| Import | Exports |
|---|---|
| `live_react` | `getHooks`, `useLiveReact`, `Link` (`index.mjs:1-3`) |
| `live_react/server` | `getRender` (`server.mjs:17`) |
| `live_react/vite-plugin` | default plugin (`vite-plugin.js:106`) |

That is the entire surface. Setup:

```js
import { getHooks } from "live_react";
import components from "../react-components";
const liveSocket = new LiveSocket("/live", Socket, { hooks: { ...getHooks(components) } });
```

```js
// js/server.js
export const render = getRender(components);
```

The registry is a plain object written by hand (`assets/copy/react-components/index.js:5-9`). There is no glob support, resolver function or name inference.

### 4.2 What a component receives

```jsx
export function Counter({ count, pushEvent }) {
  return <button onClick={() => pushEvent("inc", {})}>{count}</button>;
}

function DeepChild() {
  const { pushEvent, handleEvent } = useLiveReact();
}
```

Six functions, both as props and through context: `pushEvent`, `pushEventTo`, `handleEvent`, `removeHandleEvent`, `upload`, `uploadTo` (`hooks.js:35-46`, `utils.js:4-13`).

They are re-created with `.bind` on every render (`hooks.js:39-44`). **RUN**: after one `updated()` call, `pushEvent` has a new identity. So:

- `React.memo` never helps a component that receives them.
- An effect with `[handleEvent]` as its dependency re-subscribes on every server update.
- Every `useLiveReact()` consumer re-renders on every update, because the context value is also a new object (`context.jsx:5-7`).
- The official example avoids this with an empty dependency array and no cleanup ([ServerEvents.jsx](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/react-components/examples/ServerEvents.jsx)).

This undoes much of the benefit of the copy-on-write patching in 5.2. Binding once in `mounted()` would fix it.

### 4.3 `Link`

```jsx
<Link href="/external">Full page load</Link>
<Link patch="/same-lv?tab=2">handle_params</Link>
<Link navigate="/other-lv" replace>New LiveView</Link>
```

See 5.11.

### 4.4 Vite plugin

`liveReactPlugin({ path = "/ssr_render", entrypoint = "./js/server.js" })` (`vite-plugin.js:41,80-81`). It does three things:

1. Serves the SSR endpoint in development (`:82-101`).
2. On `.ex`/`.heex` changes, invalidates affected modules and pushes an update rather than a full reload (`:44-72`).
3. Exits when stdin closes, so Vite dies with Phoenix (`:76-77`).

### 4.5 Types

`index.d.mts` declares `LiveProps`, `LinkProps`, `useLiveReact` and `Link`. It omits `getHooks`, so a TypeScript `app.ts` fails with TS2305. [PR #43](https://github.com/mrdotb/live_react/pull/43) fixed that and was closed unmerged. `live_react/server` and `live_react/vite-plugin` have no types (`package.json:12-13`). Props are never checked across the Elixir/JS boundary.

---

## 5. Architecture and data flow

### 5.1 One prop change, end to end

Starting point: `<.react name="Counter" count={@count} socket={@socket} />` in a connected LiveView.

**Server**

1. `assign(socket, :count, 2)` puts `count` in `socket.assigns.__changed__`. Lists, maps and tuples store the old value there, scalars store `true` ([utils.ex](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/lib/phoenix_live_view/utils.ex#L98-L112)).
2. The HEEx engine builds the component's own `__changed__` with `to_component_static/5` ([engine.ex](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/lib/phoenix_live_view/engine.ex#L884-L907)).
3. `LiveReact.react/1` calls `render_flags/1`: `init` is true only if `__changed__` is nil (`live_react.ex:99-121`).
4. `prepare_assigns/2` keeps changed keys, sorts them into props, streams and slots with `extract/3` (`:124-134`), then calls `calculate_props_diff/2` (`:136`).
5. `true` in `__changed__` gives a whole-prop `replace`. Any other value is treated as the old prop and passed to `Jsonpatch.diff/3` (`:186-197`).
6. A random `test` op is prepended as a nonce so the attribute always differs (`:200`).
7. `Patch.serialize/1` makes the compact string (`patch.ex:51-53`).
8. `mark_computed_changed/3` marks `props_diff` as changed and leaves `props` unmarked, so LiveView does not resend the snapshot (`:160-175`).

**Wire.** **RUN**, complete diff for the component:

```elixir
%{0 => %{3 => "n650805r2:/nn1:2"}}   # nonce, then: replace /n with number 2
```

**Client**

9. LiveView's morphdom sees an ignored element, so it merges only `data-*` attributes ([dom.ts](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/assets/js/phoenix_live_view/dom.ts#L582-L637)) and calls the hook's `updated()` because the dataset changed.
10. `refreshProps` decodes `data-props-diff` and calls `applyPatch` (`hooks.js:55-61`).
11. `refreshStreams` does the same for `data-streams-diff` (`hooks.js:48-53`).
12. `render(hook)` builds a new element tree and calls `root.render` (`hooks.js:70-77`). React reconciles the DOM.

### 5.2 Encoding and diffing

| Attribute | Content | Sent when |
|---|---|---|
| `data-props` | Full snapshot, caret-encoded JSON | First render, dead render, or diffing off |
| `data-props-diff` | Compact ops | Every later render of the component |
| `data-streams-diff` | Compact ops | Every render if any assign is a stream |
| `data-slots` | JSON map of base64 HTML | When the slot changes |
| `data-use-diff` | `"true"` or `"false"` | Static flag telling the client which channel to read |

**Caret encoding.** A `"` inside an HTML attribute costs six bytes as `&quot;`. Swapping `"` for `^`, and escaping `~` and `^`, avoids that and stays reversible (`patch.ex:62-68`, `compactPatch.js:102-110`). `data-slots` does not use it and still pays for `&quot;` (`live_react.ex:88,298`).

**Op format.** `<op><path_len>:<path><tagged value>`, with lengths counted in UTF-16 code units so JS can use `slice` (`patch.ex:21-41,203-210`).

**Patched list, RUN.** Prepending to a two-item list sends one op, `a8:/items/0J16:{^id^:0,^t^:^z^}`.

**The reorder claim is wrong.** `guides/props-diffing.md:24-26` says reordering a list matched on `id` "does not resend the untouched entries". **RUN**, moving the last of three items to the front:

```elixir
[["remove","/v/2"], ["remove","/v/1"], ["remove","/v/0"],
 ["add","/v/0",%{"id"=>3,...}], ["add","/v/1",%{"id"=>1,...}], ["add","/v/2",%{"id"=>2,...}]]
```

That resends everything, plus the removes. It is larger than a plain replace, and every item gets a new reference, so memoised rows re-render.

Matching also works only for the atom key `:id` (`live_react.ex:203-204`). **RUN**: prepending to a list of string-keyed maps rewrites every field of every row.

**Client apply is copy-on-write.** `ensureWritablePath` clones each container on the path once per batch, then mutates (`jsonPatch.js:214-252`). Untouched items keep their identity. This is the one substantive change from live_vue's version, which mutates a reactive proxy.

### 5.3 Lifecycle

| Callback | Behaviour | Problem |
|---|---|---|
| `mounted` | Looks up the component, reads the snapshot, applies stream ops, then hydrates or creates a root (`hooks.js:81-105`) | An unknown name is not detected |
| `updated` | Applies the diff or the snapshot, depending on the static `data-use-diff` flag (`:106-112`) | Ignores a fresh snapshot in diff mode (7.1) |
| `reconnected` | Always reads the full snapshot, then stream ops (`:113-125`) | Correct |
| `destroyed` | Waits for the next `phx:page-loading-stop` before unmounting (`:126-134`) | Leaks without navigation (7.2) |
| `disconnected` | Not implemented | Components cannot show connection state |

The comment at `hooks.js:114-120` explains the reconnect case well: a fresh server process yields an empty diff, so the client must read the snapshot. The same reasoning applies to every other time `__changed__` is nil, and the code misses those.

### 5.4 Stream handling

- `Enum.any?` finds `%LiveStream{}` values under any assign name (`live_react.ex:118`).
- First render: `replace []` for each stream, then the inserts (`:210-215`). This makes rejoins idempotent.
- Later renders: `reset`, then deletes, then inserts, each item carrying `__dom_id` (`:224-261`).
- The client keeps stream contents in `hook._streams`, separate from props (`hooks.js:48-53`).
- `{...message, __dom_id}` arrives as a normal array, so React code is `messages.map(m => <li key={m.__dom_id}>)`.

Turning streams into arrays gives the framework a keyed collection while the server keeps no copy. That fits Solid's `<For>` and stores very well.

### 5.5 SSR and hydration

**Pipeline.** Dead render → `ssr_render/1` (`live_react.ex:287-296`) → `SSR.render/3` → Node or Vite → `renderToString` (`server.mjs:27`) → `raw/1` into the wrapper (`live_react.ex:94`). The template comment warns not to add newlines there, because whitespace would break hydration (`:80`).

**Whether hydration happens depends on `socket`.** This is the most confusing behaviour in the library. The rule is `ssr: init and dead`, with `dead` true if `socket` was not passed (`:112,119`). **RUN** results on the server, client column DERIVED:

| Call site | Dead render | Connected mount | Client at join |
|---|---|---|---|
| `socket={@socket}` passed | SSR, `data-ssr` present | No SSR, `data-ssr` **absent** | LiveView removes `data-ssr`, then mounts the hook. `createRoot` runs and discards the server HTML |
| `socket` omitted, as in every guide | SSR, `data-ssr` present | **SSR runs again**, and the HTML goes over the websocket | `data-ssr` survives, so `hydrateRoot` runs |

The client order comes from LiveView: `applyJoinPatch` calls `performPatch` before `execNewMounted` ([view.ts](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/assets/js/phoenix_live_view/view.ts#L624-L653)), and `mergeAttrs` removes `data-*` attributes missing from the new HTML even on ignored elements ([dom.ts](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/assets/js/phoenix_live_view/dom.ts#L618-L637)).

A user reported the first row in [#57](https://github.com/mrdotb/live_react/issues/57) with a reproduction, a correct root cause, and the note that no warning appears because `hydrateRoot` is never called. The maintainer replied "I don't think this is correct" and the issue is closed as completed. The code at the pinned SHA has the same logic.

So users get one of two bad outcomes: SSR markup thrown away, or SSR paid for twice and again on every reconnect. The official examples all pass `socket`; the README and guides never mention it.

**Hydration mismatches are not handled.** There is no `onRecoverableError`, no `suppressHydrationWarning`, and no snapshot of the props used for the dead render. When `hydrateRoot` does run, it uses props from the *connected* mount against HTML from the *dead* mount. Known sources of mismatch:

| Source | Evidence |
|---|---|
| Connected mount assigns different data | #57, "Related issue" |
| Streams are never passed to SSR, only `assigns.props` | `live_react.ex:291`. **RUN**: SSR received `%{title: "t"}` with no `messages` key |
| Non-ASCII slot text: the server gets raw HTML, the client gets `atob` output | `server.mjs:12` against `hooks.js:30`, 7.2 |
| Hook functions are undefined on the server | `utils.js:4-13` |
| `useId` collisions between roots | **RUN**: two separate `render` calls both gave `_R_0_`. No `identifierPrefix` is set |

**Streams crash SSR.** The guide's own example calls `messages.map` with no default (`guides/props-diffing.md:128-138`). **RUN**: `renderToString` throws, because `messages` is undefined. The official example works around it with `messages = []` ([Streams.jsx](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/react-components/examples/Streams.jsx)). The design spec records the missing stream data (`...-design.md:93-96`), but the user guide does not.

**Cost.** The maintainer measured pages at 1 to 2.4 seconds with SSR against about 11 ms without on a 256 MiB machine. The cause was memory pressure. At 512 MiB, individual renders took about 2 ms ([#16](https://github.com/mrdotb/live_react/issues/16)). `guides/ssr.md:7` now says 512 MiB is the minimum.

### 5.6 Slots and children

Path: `render_slot` → string → trim → base64 → JSON attribute → `atob` → `<div dangerouslySetInnerHTML>` → React child (`slots.ex:22-37`, `hooks.js:21-33`).

Limits:

| Limit | Cause |
|---|---|
| Default slot only. Named slots raise | `slots.ex:16-17` |
| No slot arguments (`:let`), so React cannot pass data back | `render_slot(@slot)` has no argument (`slots.ex:31`) |
| Always an extra wrapper `div`, which breaks flex and grid children and is invalid inside `<p>`, `<tr>`, `<ul>` | `hooks.js:29` |
| Any slot change replaces the whole `innerHTML`, losing focus, input text and scroll | `dangerouslySetInnerHTML` semantics |
| The whole slot HTML is resent for a one-character change. **RUN** | String transport defeats LiveView's diffing |
| Hooks and nested `<.react>` inside a slot do not mount in later updates | DERIVED: React inserts that DOM inside an ignored element, so LiveView never visits it. Elements present when LiveView scans at join may differ. UNVERIFIED in a browser |
| `phx-click` and similar do work | LiveView delegates from `window`. The official Slots example relies on this |

`children` is spread as positional arguments (`utils.js:16`), so with no slot `props.children` is undefined and React behaves normally.

### 5.7 Events and streams of messages

- **Client to server:** `pushEvent(event, payload, onReply)` and `pushEventTo`, straight from the hook. LiveView also returns a promise; the types allow for it with `Promise<any> | void` (`index.d.mts:4-14`).
- **Server to client:** `push_event/3` plus `handleEvent` in an effect. There is no `useLiveEvent`, so subscribing and cleaning up is manual.
- **No JS commands as props.** live_vue's `v-on:click={JS.push(...)}` has no equivalent. The design spec calls this out of scope (`...-design.md:185-192`).
- Issue [#45](https://github.com/mrdotb/live_react/issues/45) asked whether events back to LiveView were possible at all. The answer was yes, but undocumented. The guides still have no events page.

### 5.8 Forms and validation

The server half exists. `Phoenix.HTML.Form` becomes `%{name, values, errors, valid}`, with nested embeds and associations, and interpolated error messages (`encoder.ex:245-400`).

- Errors are interpolated but **not translated**: `translate_error/1` ignores Gettext (`:386-399`).
- Both `:action` and `used_input?` are dropped, so a component cannot tell an untouched field from an invalid one.
- The React half does not exist. The guide's example sends `pushEvent("validate", { email })` on every keystroke, with a controlled input bound to the server value (`guides/props-diffing.md:92-102`). Under latency, typed characters would be overwritten by older server values (DERIVED).

**AshPhoenix forms raise. RUN** with ash 3.33.3 and ash_phoenix 2.3.25:

| Form | Result |
|---|---|
| `AshPhoenix.Form.for_create/3 \|> to_form()` | `BadMapError: expected a map, got: nil`, from `Map.merge(form.data)` at `encoder.ex:331` |
| Same, after `validate/2` | same error |
| `for_update/3 \|> to_form()` | `Protocol.UndefinedError` for the resource struct |

Only Ecto changesets have a dedicated branch (`encoder.ex:322,371`). Every sibling with an encoder in this lineage should be assumed to have the same gap until tested.

**Hybrid forms** are the pattern that works today: a React input inside a HEEx `<.form phx-change>`, rendering a hidden input with the right `name`. It needs no library support ([HybridForm.jsx](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/react-components/examples/HybridForm.jsx)).

### 5.9 Uploads

`UploadConfig` encodes to `ref`, `name`, `accept`, `max_entries`, `auto_upload`, `entries`, `errors` (`encoder.ex:198-225`). Components call `upload(name, files)`. There is no helper for progress, cancelling or drag and drop, no example, and no note that LiveView needs a matching file input in the DOM.

### 5.10 Shared state between roots

**There is none.** Each `<.react>` is its own `createRoot` or `hydrateRoot` (`hooks.js:100-102`), wrapped in its own `LiveReactProvider` holding only the six functions (`utils.js:15-23`). React context cannot cross roots, so a theme, query client or store provider must be repeated inside every component.

- [#50](https://github.com/mrdotb/live_react/issues/50), still open, asks for a "global" provider. The maintainer's advice is to pass the data to each component from LiveView.
- The official Context example shares state only *within* one component ([Context.tsx](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/react-components/examples/Context.tsx)).
- There is no setup hook, so users cannot wrap every root. live_vue offers this through `createLiveVue({ setup })`.
- The workaround is a module-level store. Under SSR the Node worker is long lived, so module state would leak between requests (DERIVED).

React would allow one root with a portal per component, sharing context. The library does not try this. Solid has an easier answer: module-level signals already work across roots, and `runWithOwner` or a shared parent owner can carry context.

### 5.11 Navigation and `Link`

`link.jsx` is 39 lines. For `patch` and `navigate` it renders the attributes LiveView's own `<.link>` renders:

```jsx
"data-phx-link": navigate ? "redirect" : "patch",
"data-phx-link-state": replace ? "replace" : "push",
```

LiveView's click listener on `window` finds the nearest `data-phx-link` and does the rest, including modified clicks and a fallback to normal navigation when disconnected ([live_socket.ts](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/assets/js/phoenix_live_view/live_socket.ts#L1580-L1625)). The component holds no navigation logic, so it tracks LiveView's behaviour. This is the right design.

Weak points:

- No `method` or CSRF support, unlike `<.link>`.
- With no destination it renders `href="#"` (`link.jsx:23`). If both `patch` and `navigate` are given, `navigate` wins silently (`:28-29`).
- The documented form `<.react name="Link" navigate="/x">` (`guides/installation.md:196-200`) creates a whole React root for one anchor and forwards the hook functions onto it. **RUN**: React logs "does not recognize the `pushEvent` prop on a DOM element" and similar for the others. Real HEEx `<.link>` is always better there.
- There is no programmatic navigation. live_vue and live_svelte have `useLiveNavigation`.

### 5.12 Lazy loading and code splitting

The library contains no lazy-loading code. The README feature refers to ordinary `React.lazy` with `Suspense` inside a user component ([Lazy.jsx](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/react-components/examples/Lazy.jsx)). [#24](https://github.com/mrdotb/live_react/issues/24), to document it, has been open since December 2024.

| Approach | Result |
|---|---|
| `React.lazy` inside a component with `Suspense`, client only | Works |
| Same, under SSR | `renderToString` does not wait. **RUN**: it emits the fallback with an "aborted" template. Once the worker has the module loaded, later requests render it fully, which matches **LIVE** output. Output therefore depends on worker warmth |
| `React.lazy` directly in the registry, under SSR | **RUN**: throws "A component suspended while responding to synchronous input" |
| Registry entry as `() => import("./X")` | Not supported. `mounted()` treats the value as a component (`hooks.js:87`) |

React itself is always in the main bundle, because `hooks.js:1-2` imports it statically. The maintainer confirmed this in [#9](https://github.com/mrdotb/live_react/issues/9).

**Lazy chunks load the whole app a second time in production. LIVE:**

```text
page loads    /assets/app-db8ab78280f778225a82ef8637a0195b.js?vsn=d   (490,061 bytes)
which imports ./lazy-component.js
which begins  import{j as e}from"./app.js"                            (490,061 bytes, HTTP 200)
```

The template disables Vite's hashing (`assets/copy/vite.config.js:50-55`) so `phx.digest` can add its own. But `phx.digest` does not rewrite JS imports, so the chunk imports the undigested `app.js`. ES modules are identified by URL, so the browser fetches and runs the app again: a second React, a second `LiveSocket` (DERIVED from module semantics). A lazy component using hooks would call the second React instance and likely fail with "invalid hook call" (UNVERIFIED).

The live_vue author named this conflict in 2024: "It's impossible to use both and it's a problem when using lazy components" ([PR #12](https://github.com/mrdotb/live_react/pull/12)). It remains unsolved in the shipped template.

### 5.13 Errors, tooling, HMR, deployment

- **Errors:** no error boundary, no `onUncaughtError`, no SSR fallback. See 7.3.
- **Installer:** the guide has 14 numbered steps (`guides/installation.md:13-239`), with a duplicated step 7. There is no Igniter installer, unlike live_vue and live_svelte.
- **Bundler:** Vite only since 1.0.0-rc.0. The maintainer gives the reasons in [PR #12](https://github.com/mrdotb/live_react/pull/12): mismatched client and SSR builds from separate watchers, noisy logs, and limited configuration.
- **HMR:** React refresh through `@vitejs/plugin-react` for components, plus the `.heex` invalidation in 4.4. The guide also shows LiveView's `notify` option for stateful reloads (`installation.md:222-239`).
- **Deployment:** Node is needed at build time, and at run time for SSR (`guides/deployment.md:114`). The guide still installs Node 19 (`:29,88,109`), which is long past end of life. The example app uses Node 20.
- **Umbrella apps:** unsupported by the maintainer's choice ([#49](https://github.com/mrdotb/live_react/issues/49)).

---

## 6. What is excellent

| Adopt | Why | Where |
|---|---|---|
| **The size of the core** | The first Vite release did props, events, SSR and hydration in 338 lines of Elixir and 188 of JS. A reader can hold it all in their head | tag `v1.0.0-rc.0` |
| **`Link` as attributes only** | Reuses LiveView's click handling, so there is nothing to drift | `link.jsx:20-32` |
| **Streams as keyed arrays** | Ordinary framework code over a server collection that keeps no copy | `live_react.ex:208-261` |
| **Reset-then-insert on first render** | Rejoins converge with no special client logic | `live_react.ex:210-215` |
| **Structural sharing on apply** | Untouched items keep identity. Solid's store updates give a finer version of this | `jsonPatch.js:192-252` |
| **Encoder that refuses unknown structs** | Stops fields leaking to the browser, and the error lists the fixes | `encoder.ex:110-144` |
| **Testing what is sent, not the final HTML** | Caught a real bug that HTML assertions could not | `test/live_react_change_tracking_test.exs:16-23` |
| **Lookup errors that list candidates** | Cheap, and very useful to people and agents | `test.ex:131-148` |
| **SSR behind a one-function behaviour with telemetry** | Easy to swap or measure | `ssr.ex:31-47` |
| **Vite exits with Phoenix** | Two lines prevent orphaned dev servers | `vite-plugin.js:76-77` |
| **Caret encoding** | A large saving in attribute-based transport for almost no code | `patch.ex:62-68` |

### The minimal viable core

At `v1.0.0-rc.0`, `lib/live_react.ex` has 76 lines of code and `hooks.js` has 55, ignoring blanks and comments. That 131-line pair delivers the main value: LiveView assigns in, React out, events back.

Six ideas do the work:

1. One `div` with a stable `id`.
2. `phx-update="ignore"`, so the framework owns the children.
3. Props in a `data-*` attribute, which LiveView still updates on ignored elements.
4. A hook that maps `mounted`, `updated` and `destroyed` to mount, set props and unmount.
5. A name-to-component registry.
6. The hook's own methods passed to the component.

An untested sketch of the same core for Solid:

```elixir
def solid(assigns) do
  assigns = assign(assigns, :props, assigns_to_attributes(assigns, [:id, :name]))
  ~H"""
  <div id={@id} phx-hook="Solid" phx-update="ignore"
       data-name={@name} data-props={Jason.encode!(Map.new(@props))}></div>
  """
end
```

```js
mounted() {
  const [props, setProps] = createStore(JSON.parse(this.el.dataset.props));
  this.setProps = setProps;
  this.dispose = render(() => createComponent(registry[this.el.dataset.name], mergeProps(props, { live: this })), this.el);
},
updated() { this.setProps(reconcile(JSON.parse(this.el.dataset.props))); },
destroyed() { this.dispose(); }
```

`reconcile` does on the client what `Jsonpatch`, the wire format and `jsonPatch.js` do together, at the cost of resending the snapshot. That trade is worth measuring before writing a diff protocol.

### What grew on top

| Layer | live_react | Others |
|---|---|---|
| Core at 1.1.0 | 539 Elixir, 336 JS | |
| Diffing, streams and encoder in 2.0 | total becomes 1,389 and 770, about 2.4 times larger | live_vue wrote it, live_react ported it |
| Form hook | none | `useLiveForm`: live_vue 628 lines, live_svelte 521, live_solidjs 530 |
| Upload hook | none | live_vue in `use.ts`, live_svelte 289, live_solidjs 234 |
| Event, navigation, connection and reply hooks | none | live_vue, live_svelte |
| Igniter installer | none | live_vue 794, live_svelte 798 |
| Shared props, injection between components, inline sigils | none | live_vue |
| QuickBEAM SSR | none | live_vue |
| Library total, Elixir and JS | 1,389 and 770 | live_vue 2,990 and 3,068; live_svelte 2,522 and 2,366; live_solidjs 1,138 and 1,801 |

Line counts are raw `wc -l` at `32b2bf3`, `b379935` (live_vue), `767b2d7` (live_svelte) and `28643db` (live_solidjs). live_vue's figure includes a 215-line benchmark.

**live_solidjs is structurally a copy of live_react.** The Elixir modules have the same names and layout, minus `patch.ex` and with a different encoder and form hooks, and its ignore files still contain `live_react_examples/deps/` (`.prettierignore:2`). Many defects below may carry over and should be checked there.

---

## 7. What is weak

### 7.1 Diffing can leave the browser wrong, silently

All three arrived with 2.0, where diffing became the default. In 1.x every update sent full props, so none could occur. `diff={false}` avoids all of them.

**A. Props computed from an assign get a diff against the wrong value.** `calculate_props_diff/2` assumes `changed[k]` is the prop's previous value (`live_react.ex:189-197`). For `items={Enum.filter(@items, & &1.v)}`, LiveView stores the old value of `@items`, not of the filtered list ([engine.ex](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/lib/phoenix_live_view/engine.ex#L893-L900)). **RUN:**

| Step | Value |
|---|---|
| Client holds | `[{id: 1, v: true}]` |
| Server item 2 becomes visible, so the prop should be | `[{id: 1, ...}, {id: 2, v: true}]` |
| Patch sent | `replace /items/1/v true` |
| Client applies it | throws `TypeError` inside `updated()` |

live_vue has the same bug open as [#160](https://github.com/Valian/live_vue/issues/160), filed on 2026-11-30, after live_react had copied the design in July. No live_react issue exists yet. The same report shows a crash when the old value is a struct the encoder rejects.

**B. `<.react id="x" {@props} />` never updates.** LiveView sets `__changed__: nil` whenever a tag has a dynamic spread ([engine.ex](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/lib/phoenix_live_view/engine.ex#L841-L845)). The server then sends a full snapshot with an empty diff, but `data-use-diff` stays `"true"`, so the client reads only the empty diff. **RUN:** the server sent `n = 2`, the component kept `n = 1`. Without an explicit `id`, the counter produces a new id each time (`T-3`, then `T-4`), so the component remounts and loses its state.

**C. The same happens when a branch switches but the `id` does not**, for example an `if`/`else` that renders the same component both ways. **RUN** on the server side: full snapshot, empty diff.

**D. Deltas in attributes can be lost (DERIVED).** While an ancestor such as a form waits for an event reply, LiveView patches a hidden clone of it and applies the final result later ([dom_patch.ts](https://github.com/phoenixframework/phoenix_live_view/blob/v1.2.15/assets/js/phoenix_live_view/dom_patch.ts#L434-L441)). Two updates in that window leave only the second `data-props-diff`. A snapshot survives this and a delta does not. UNVERIFIED in a browser, and worth reproducing before Gizzard puts any delta in an attribute.

The common cause: diffs have no base version, so neither side can tell that a patch does not apply.

### 7.2 Lifecycle and content bugs

- **Unmounting waits for a navigation that may never come.** `destroyed()` defers to the next `phx:page-loading-stop` (`hooks.js:126-134`). **RUN:** nothing unmounts until that event fires. Removing a component with `:if` leaves its timers and effects running. LiveView emits the event only for joins, navigation, and pushes that request page loading. [PR #55](https://github.com/mrdotb/live_react/pull/55) fixed this with a test and was closed; the maintainer said the event is guaranteed and that early unmounting causes a flash before navigation. live_vue's author accepted the same report as a bug ([#142](https://github.com/Valian/live_vue/issues/142)).
- **Slots corrupt non-ASCII text.** The client uses bare `atob` (`hooks.js:30`), which does not decode UTF-8. **RUN:** `zażółć é` becomes mojibake. live_vue and live_svelte both decode correctly (`live_vue/assets/utils.ts:398-408`, `live_svelte/assets/js/live_svelte/utils.ts:33-36`). All of live_react's slot tests use ASCII.

### 7.3 SSR failures take the page down

- **Any Vite SSR error crashes the render.** `ViteJS.render/3` returns `{:error, message}` (`vite_js.ex:29-42`), which passes straight through `parse_render_body/1` to `@ssr_render[:html]`. **RUN** with Vite stopped: `FunctionClauseError in Access.get/3`. The useful message, "Unable to connect to Vite", is visible only as an argument in the trace.
- **The real error message is lost.** The plugin sends `JSON.stringify({ error: e })` (`vite-plugin.js:95`). `Error.message` is not enumerable, so **RUN** gives `{"error":{}}`, and the Elixir clause expecting `"message"` cannot match an ordinary error.
- **In production, a component that throws gives a 500.** Only `SSR.NotConfigured` is rescued (`live_react.ex:292-295`). There is no fallback to client rendering. NodeJS calls default to a 30 second timeout.
- **A missing configuration, by contrast, is silent.** `NotConfigured` becomes `nil` and its helpful message is discarded. **RUN:** no log output.
- **2.0's template breaks SSR in releases.** 1.1.0 bundled everything for production SSR with `noExternal: true`. Commit `aac3166`, titled "chore: bump deps", replaced it with `external: ["react", ...]` (`assets/copy/vite.config.js:16-25`). `priv/react-components/server.js` then imports `react` from a place with no `node_modules`. The example app documents this and restores `noExternal: true` for builds ([vite.config.js:22-45](https://github.com/mrdotb/live_react_examples/blob/e571b7b9e43069e4f1f20f6914fa8cd0828520a2/assets/vite.config.js#L22-L45)). The fix never reached the library's template. DERIVED; I did not build a release.
- **An unknown component name gives no clear error in the browser.** **RUN:** `mounted()` renders an element of type `undefined` without complaint, and React later reports a generic "Element type is invalid". The server does check (`server.mjs:20-22`).

### 7.4 Smaller problems

| Problem | Where |
|---|---|
| `class` changes after mount never reach the DOM, since LiveView merges only `data-*` on ignored elements | `live_react.ex:93` (DERIVED) |
| Automatic ids depend on render order. A component shown only when connected shifts the rest | `live_react.ex:300-306` (DERIVED) |
| Requires LiveView `>= 0.18.0`, but matches the 5-element stream tuple that has `update_only`. 1.0.17 has no such field, 1.1.0 does. Streams should crash on 1.0.x | `mix.exs:47`, `live_react.ex:241` (DERIVED) |
| `tsconfig.json` includes `react/**/*`, a folder renamed to `react-components` in 2024 | `assets/copy/tsconfig.json:29` |
| `@/*` resolves to `./*` in TypeScript but `./react-components` in Vite | `tsconfig.json:25-27`, `vite.config.js:26-29` |
| `package.json` `module` points at a file that does not exist | `package.json:6` |
| React 19 with React 18 types | `assets/copy/package.json:12-13,24-25` |

### 7.5 Documentation that misleads, including for agents

| Location | Says | Actually |
|---|---|---|
| `CLAUDE.md:199` | `<Link to="/path" navigate={true}>` | There is no `to` prop. This passes `href={true}` to the anchor, so it goes nowhere |
| `CLAUDE.md:190` | `export { render } from "live_react/server"` | Only `getRender` is exported |
| `lib/live_react/test.ex:20,35,70-73` | `handlers`, `v-on`, `v-component` | Vue concepts that do not exist here |
| `guides/props-diffing.md:24-26` | Reordering resends nothing | Resends everything (5.2) |
| `guides/props-diffing.md:17-18` | `data-props` "stays current" | It is stale after the first diff. It is refreshed only on rejoin or when LiveView renders without change tracking |
| `lib/live_react.ex:55` | `socket` is optional and minor | It controls double SSR and hydration |

`CLAUDE.md` is also excluded from the Hex package (`mix.exs:62-64`), so an agent working in a consuming app never sees it. There is no `usage-rules.md`.

### 7.6 Recurring user pain

| Theme | Issues |
|---|---|
| **Setup and versions** | [#51](https://github.com/mrdotb/live_react/issues/51) (open), [#49](https://github.com/mrdotb/live_react/issues/49), [#46](https://github.com/mrdotb/live_react/issues/46), [#32](https://github.com/mrdotb/live_react/issues/32), [#22](https://github.com/mrdotb/live_react/issues/22), PR [#53](https://github.com/mrdotb/live_react/pull/53) |
| **TypeScript** | [#52](https://github.com/mrdotb/live_react/issues/52), [#41](https://github.com/mrdotb/live_react/issues/41), PR [#43](https://github.com/mrdotb/live_react/pull/43) |
| **SSR and hydration** | [#57](https://github.com/mrdotb/live_react/issues/57), [#16](https://github.com/mrdotb/live_react/issues/16), [#26](https://github.com/mrdotb/live_react/issues/26) (open, SSR without Node) |
| **Splitting and multiple bundles** | [#9](https://github.com/mrdotb/live_react/issues/9), [#24](https://github.com/mrdotb/live_react/issues/24) (open), [#25](https://github.com/mrdotb/live_react/issues/25) |
| **Sharing state** | [#50](https://github.com/mrdotb/live_react/issues/50) (open), [#35](https://github.com/mrdotb/live_react/issues/35) |
| **Undocumented features** | [#45](https://github.com/mrdotb/live_react/issues/45) |

Setup is the largest group. None of the published issues mention the diffing bugs in 7.1, probably because 2.0 is recent and its failures are silent.

**Still needs a browser:** hydration behaviour in 5.5, lost deltas in 7.1 D, the double bundle's effect on hooks in 5.12, and hooks inside slots in 5.6.

---

## 8. History and direction

| Version | Date | Change |
|---|---|---|
| 0.1.0 | 2024-06-29 | Initial release, client only, esbuild |
| 0.2.0-rc.0 | 2024-09-17 | SSR through esbuild |
| 1.0.0-rc.0 | 2024-10-05 | **Breaking:** Vite replaces esbuild. JS ships in the Hex package, not npm |
| 1.0.0-rc.2 | 2024-12-01 | `react` folder renamed to `react-components` |
| 1.0.0-rc.3 | 2024-12-08 | Default slot |
| 1.0.0 | 2025-03-10 | Context provider, TypeScript types |
| 1.1.0 | 2025-06-22 | `Link`, from a community PR |
| 2.0.0 | 2026-09-01 | **Breaking:** encoder protocol. Diffing, streams, built-in encoders |

### What changed in 2.0.0, and why

**The reason was payload size.** Every update resent all props, so a component with a large list resent it whenever anything changed (`guides/props-diffing.md:3-5`). Streams also had no way to reach React, because LiveView keeps no snapshot of them (`...-design.md:13-18`).

**The breaking change follows from diffing.** `Jason.Encoder` returns a string, but a diff needs maps, so 2.0 adds `LiveReact.Encoder` (`guides/upgrading-to-2.0.md:76-81`). Requiring an explicit implementation also stops structs leaking fields.

Migration steps from the guide:

1. Update to `~> 2.0`, then run `mix deps.get` and `npm install --prefix assets`.
2. Add `@derive LiveReact.Encoder` to every struct passed as a prop. Otherwise rendering raises.
3. Watch components that update often. Use `diff={false}` if one misbehaves.

Not mentioned in the guide: the `__meta__` and unloaded-association failures (3.2), a new requirement for `:jsonpatch`, `get_react/2` returning stale `props` after an update, and the changed SSR build template (7.3).

**Diffing was on by default from the start**, by choice, to match live_vue (`...-design.md:178-181`). A silent-staleness bug was found and fixed two days before release: a call site without `socket` stopped updating entirely ([PR #58](https://github.com/mrdotb/live_react/pull/58)). The bugs in 7.1 belong to the same family.

**It was ported, not designed.** The spec describes `Patch` as "near-verbatim" and the stream code as "verbatim" from live_vue (`...-design.md:55-60,73-77`). The React-specific part is copy-on-write apply. The port copied live_vue's bugs with its features.

### Stated direction

- `useLiveForm` is the only roadmap item (`README.md:58-65`).
- Open wishes: SSR through a Deno NIF ([#26](https://github.com/mrdotb/live_react/issues/26)), lazy-loading docs ([#24](https://github.com/mrdotb/live_react/issues/24)), a comparison with Inertia ([#34](https://github.com/mrdotb/live_react/issues/34)), i18n ([#11](https://github.com/mrdotb/live_react/issues/11)).
- The maintainer keeps scope small. He declined version bumps to the example app because "after you install live_react you own the vitejs config already" ([PR #53](https://github.com/mrdotb/live_react/pull/53)). A user in that thread asked whether the project was dead.
- Early on a contributor proposed one shared core for all the `live_*` libraries. The maintainer thought it would be too much to maintain ([#2](https://github.com/mrdotb/live_react/issues/2)). The verbatim ports since then suggest the shared part is large.

---

## 9. Ideas for Gizzard

Ranked by how much they affect correctness and design.

1. **Never use `__changed__` values as the previous prop.** Use it only to learn *that* a prop may have changed. Either diff against the last encoded props that Gizzard itself sent, or send the whole changed prop and let Solid's `reconcile` find the difference. This removes 7.1 A completely.

2. **Let each payload say what it is.** Replace the static `data-use-diff` flag with one attribute that holds either a snapshot or a patch, plus a version and the version it is based on. On a mismatch, the client asks for a snapshot. This removes B and C, and turns D into a recoverable event rather than silent corruption.

3. **Start with whole changed props plus `reconcile`, and measure before adding a patch protocol.** live_react's client and server patch code is over 600 lines and holds its worst bugs. Solid updates only the DOM that depends on changed fields, so the client-side gain from patches is smaller than in React. Bandwidth is the only remaining reason.

4. **Make SSR and hydration correct by construction.**
   - Mark server HTML with something the join patch cannot remove, not a `data-*` attribute the connected render omits.
   - Keep the exact props used for the dead render, hydrate with those, then apply the connected props as an update.
   - Never render on the server for a connected mount.
   - Do not make correctness depend on passing `socket`. Inject it at compile time, or detect a dead render another way.
   - Give each root a unique id prefix. Solid's `renderId` option exists for this.
   - Include initial stream items in the SSR props.

5. **Never let SSR break a page.** On failure, log the component, the error and the fix, emit telemetry, and render on the client. In development, show the error in the page. Warn once if SSR is enabled but not configured.

6. **Dispose at once when a component is removed.** Solid's `dispose` is synchronous. Handle the navigation flash separately, only when a navigation is in progress. Test it with `:if`.

7. **Solve bundling as a feature.** Let Vite hash files and read its manifest from Elixir, so `phx.digest` never touches JS. Accept lazy registry entries such as `import.meta.glob("./**/*.tsx")`, await them in `mounted()`, and preload the chunks the page uses. Add a production test that fails if any module loads under two URLs.

8. **Support Ash from the first release.** Test the encoder with `AshPhoenix.Form` create and update forms, nested forms, resources, `Ash.NotLoaded`, `Ash.ForbiddenField`, `Decimal` and `Ash.CiString`. For resources, default to public fields, which Ash already declares.

9. **Check component names and props at compile time.** Declare `attr :name, required: true`, and check names against the files on disk. Generating typed function components, such as `<.counter count={@count} />`, would also give HEEx's own checks for props and free `id`, `name` and `class` for use as props.

10. **Offer one app-wide setup function and real shared state.** A single wrapper for providers answers #50. Under Solid, a shared owner per LiveView can carry context to every island. Reset shared state for each SSR request.

11. **Keep function identities stable.** Bind hook methods once in `mounted()`. In Solid, expose them through a context accessor such as `useLive()`, not as props, so they never collide with user props or reach a DOM element.

12. **Render slots without strings if possible.** Look for a way to let LiveView own the slot's DOM and have Solid place that node. That would keep hooks, focus and LiveView's own diffing. If strings are used first, decode UTF-8 properly, avoid the wrapper `div`, and support named slots.

13. **Copy the `Link` design**, and add `method`, a development warning for conflicting destinations, and a `useNavigate` equivalent.

14. **Ship an Igniter installer and `usage-rules.md` inside the package**, and compile every documented snippet in CI. Setup is the most common complaint here, and `CLAUDE.md` shows how quickly unchecked agent docs go wrong.

15. **Test where these bugs live.** Add a browser suite covering hydration, `{@spread}`, computed props, branch switches, removal with `:if`, reconnecting, non-ASCII slots, and lazy chunks in a production build. Add a property test: for any sequence of assigns, client props must equal server props. That one property would have caught A, B and C.

### What to copy, change and skip

| Copy | Change | Skip |
|---|---|---|
| Six-idea core, attribute-only `Link`, streams as arrays, strict encoder, SSR behaviour | Diff base, payload format, hydration marker, unmount timing, slot transport, bundling | `socket` as an optional prop, a process-dictionary id counter as the only identity, `<!-- preload -->`, running tests with diffing off |
