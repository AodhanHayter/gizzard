# live_svelte: prior-art report for Gizzard

Slice: `woutdp/live_svelte`, read at commit `767b2d7c728c8ebd4eb870a233aa0cb0d16ad895` (2026-09-25).

**How to read the citations.** A bare `path:LINE` is relative to the live_svelte repo at that SHA. `LV:` means `phoenix_live_view` 1.1.25, the version `mix.lock` pins, under `assets/js/phoenix_live_view/`. `#N` is an issue and `PR #N` a pull request at `https://github.com/woutdp/live_svelte/issues/N` (GitHub redirects PRs). `D#N` is a discussion at `https://github.com/woutdp/live_svelte/discussions/N`.

**Evidence labels.** `[RUN]` means I executed the library's own code and saw the result. The method is in [Appendix A](#appendix-a-how-the-run-results-were-produced). `[CODE]` means I read it in source. `INFERRED` and `UNVERIFIED` mean what they say.

## The short version

1. **live_svelte's diffing does not shrink the wire.** Every update sends the JSON Patch *and* the full value of each changed prop. Flipping one boolean in a 200-row list sent 22,405 bytes. The patch alone was 55 bytes. `[RUN]`
2. **Patches carried in DOM attributes can be lost for good.** LiveView coalesces patches under a locked ancestor, so two patches become one. The client then diverges from the server with no error. `[RUN]`
3. **The client half is a very good match for Solid.** A `$state` proxy mutated in place re-runs only the bindings that read the changed path. This is what a Solid store does. `[RUN]`
4. **Several headline features are broken at HEAD:** `~V` with more than one assign, `~V` with streams, automatic DOM ids with two or more components, and SSR hydration inside a LiveView. All four `[RUN]`.
5. **The largest group of issues is build setup (31%), then SSR (18%).** Users of this family struggle with toolchains and Node far more than with the component model.

---

## 1. Snapshot

| Item | Value | Source |
|---|---|---|
| Repo | https://github.com/woutdp/live_svelte, default branch `master` | GitHub API |
| Pinned SHA | `767b2d7c728c8ebd4eb870a233aa0cb0d16ad895` | `git rev-parse HEAD` |
| Version | 0.18.0 in `mix.exs:4`; npm manifest still says `0.18.0-rc0` | `package.json:3` |
| Last release | 0.18.0, 2026-04-17. HEAD has unreleased fixes, including the SSR `nil` fix (PR #216) | hex.pm API, `CHANGELOG.md:8` |
| Created | 2023-02-21, the oldest of the family | GitHub API |
| Popularity | 1,660 stars, 77 forks; 295,202 Hex downloads, 40,604 recent | GitHub and hex.pm APIs |
| Maintainers | Wout De Puysseleir (`woutdp`, 305 commits, author) and Denis Donici (`gevera`, 49 commits). gevera did most of the 2026 work and ran the 0.17 and 0.18 releases | contributors API, PRs #199 to #213 |
| Tracker | 125 issues (14 open, 111 closed), 66 PRs, 28 discussions | `gh` |

**Issue volume by year:** 2023: 65, 2024: 39, 2025: 16, 2026: 5. The median time to close is 4.4 days, but this hides a long tail. Many old issues were closed in bulk in April and July 2026 as "fixed by 0.18" or "stale" (#133, #173, #180, #192).

### Size

The repo tracks 1,167 files; 1,051 are `example_project/`. The library core is small.

| Part | Lines | Files |
|---|---|---|
| Elixir `lib/` | 2,522 | 12. The installer alone is 798 and `svelte/1` with helpers is 543 |
| JS `assets/js/live_svelte/` (non-test) | 2,410 | 13. `useLiveForm.ts` 521, `types.d.ts` 426, `vite_plugin.js` 291 |
| Guides | 2,977 | 14, plus a 1,165-line README |

### Test shape

- **Elixir:** 232 tests, all passing on Elixir 1.19.5 / OTP 28. `[RUN]`
- **JS:** 214 Vitest tests in 8 files, all passing. `[RUN]` They cover composables, `jsonPatch`, the Vite plugin, and utils.
- **The hook itself has no unit test.** There is no `hooks.svelte.test.*`. A comment calls it "impractical" (`assets/js/live_svelte/hooks.svelte.js:139-143`). It is practical: Appendix A does it.
- **E2E:** 30 Wallaby modules, 130 tests, in `example_project/test/` (counts from the PR #218 description).
- **CI does not run.** Both workflows trigger on branch `main` (`.github/workflows/elixir.yml:3-7`, `frontend.yml:3-7`), but the default branch is `master`. The Actions API lists 5 runs in total. All 5 come from a workflow that PR #218 proposes. The jobs also use `working-directory: live_svelte`, a folder that does not exist in the repo.

### Dependencies

Elixir (`mix.exs:114-139`; resolved versions from `mix.lock`):

| Dep | Requirement | Locked | Role |
|---|---|---|---|
| `phoenix` | `>= 1.7.0` | 1.8.4 | |
| `phoenix_live_view` | `~> 1.0` | 1.1.25 | |
| `phoenix_html` | `>= 3.3.1` | 4.3.0 | |
| `phoenix_vite` | `~> 0.4` | 0.4.1 | **hard dep**, build and dev server |
| `nodejs` | `~> 3.1` | 3.1.3 | **hard dep even with SSR off** |
| `jsonpatch` | `~> 2.3` | 2.3.1 | diffing |
| `telemetry` | `~> 0.4 or ~> 1.0` | 1.3.0 | |
| `igniter` | `~> 0.6`, optional | 0.7.2 | installer |
| `jason`, `ecto`, `phoenix_ecto` | optional | jason 1.4.4 | |

It needs Elixir `~> 1.17` (`mix.exs:11`) and OTP 27+, because it calls Erlang's `:json` (`CHANGELOG.md`, 0.17.0).

npm (`package.json`): **no runtime or peer dependencies**. `svelte ^5.53.7` is only a `devDependency`, yet the shipped hook imports it at runtime (`hooks.svelte.js:2`). A wrong Svelte major version therefore gives no install warning; see #157 and #59. The installer writes `svelte ^5.0.0`, `@sveltejs/vite-plugin-svelte ^7.0.0`, and `vite ^8.0.0` into the app (`lib/mix/tasks/live_svelte.install.ex:371-388`).

---

## 2. Feature inventory

| Feature | Elixir | JS | How it works | Maturity |
|---|---|---|---|---|
| Render component | `lib/live_svelte.ex:71-165` | `hooks.svelte.js:100-133` | Function component renders a `phx-hook` div with JSON in `data-*`; the hook mounts Svelte into an inner div | solid |
| Fine-grained prop updates | `live_svelte.ex:176-248` | `hooks.svelte.js:58-85` | Props live in one `$state` proxy, mutated in place | solid on the client |
| JSON Patch props diff | `live_svelte.ex:255-301` | `jsonPatch.js:48-190` | `Jsonpatch.diff` per top-level key; ops go in `data-props-diff` | **partial**: correct client effect, no wire saving, can lose updates |
| `diff={false}` / `enable_props_diff` | `live_svelte.ex:230-234` | `hooks.svelte.js:80-84` | Full replacement by key | solid |
| Automatic DOM id | `live_svelte.ex:431-496` | none | Explicit `id`, then `key`, then `id`/`key`/`index`/`idx` in props, then a process-dict counter | **broken** for two or more counter-based components |
| `~V` sigil | `live_svelte.ex:524-542` | none | Macro writes a `.svelte` file, then renders it by name | **broken** past one assign |
| `use LiveSvelte.Components` | `lib/components.ex:9-59` | none | Generates one function per top-level `.svelte` file | partial: no subfolders, no recompile on new files |
| Slots | `lib/slots.ex:7-58` | `hooks.svelte.js:11-30`, `render.ts:29-37` | Slot HTML is rendered on the server, base64-encoded, and wrapped as a raw snippet | partial: DOM is recreated on every update |
| `:loading` slot | `live_svelte.ex:64-66`, `:102-107`, `:161` | `hooks.svelte.js:114-116` | Placeholder HTML cleared at mount | solid, only with `ssr={false}` |
| SSR with Node | `lib/ssr/node_js.ex:45-67` | `render.ts:15-57` | Pool of Node processes over stdio | partial, see section 5.4 |
| SSR with Vite in dev | `lib/ssr/vite_js.ex:27-78` | `vite_plugin.js:267-286` | HTTP POST to `/ssr_render` | partial: errors are swallowed |
| Hydration | `live_svelte.ex:149` | `hooks.svelte.js:118` | `hydrate` if `data-ssr` is present | works in dead views, **never happens in LiveViews** |
| Streams | `live_svelte.ex:306-399` | `jsonPatch.js:80-107` | `%LiveStream{}` inserts/deletes become custom patch ops | solid as an attribute; the documented form raises |
| Events to server | none | `composables.ts:60-76` | Passes the raw hook through a `live` prop or context | solid |
| Events from server | none | `composables.ts:98-106` | `handleEvent` with cleanup | solid |
| Event replies | none | `useEventReply.ts:69-174` | Promise plus `data`/`isLoading` stores | solid; one in-flight call per composable |
| Connection state | none | `hooks.svelte.js:144-154`, `composables.ts:126-137` | `disconnected`/`reconnected` flip a `$state` | solid |
| Navigation | none | `composables.ts:162-191`, `Link.svelte` | Calls LiveSocket internals; `Link` sets `data-phx-link` | works, relies on private API |
| Forms | `lib/live_svelte/encoder.ex:71-235` | `useLiveForm.ts:190-521` | Encodes `Phoenix.HTML.Form`; client field stores | partial: overwrite race, wrong docs |
| Uploads | `encoder.ex:306-353` | `useLiveUpload.ts:121-289` | Builds a hidden live file input | partial: relies on private attributes |
| Struct encoding | `encoder.ex:1-33`, `:355-410` | none | Protocol with `@derive only:/except:` | **unsafe default**, see 7.1 |
| Gettext form errors | none | none | none | **documented but missing** |
| Test helper | `lib/live_svelte/test.ex:50-76` | none | Parses `data-*` attributes with LazyHTML | partial |
| Installer | `lib/mix/tasks/live_svelte.install.ex` | none | Igniter plus string replacement | works on a fresh 1.8 app, brittle elsewhere |
| Vite HMR and auto-discovery | `lib/reload.ex` | `vite_plugin.js:191-264` | `virtual:live-svelte-components` | solid |
| SSR telemetry | `lib/ssr.ex:58-65` | none | `:telemetry.span` | solid, wrongly documented |
| Code splitting / lazy load | none | `vite_plugin.js:61-75` | All components are static imports | missing |
| Shared state between islands | none | example only | Module-level store file | user land |
| `live_json` | removed in 0.18 | removed | See 5.2 | removed |

---

## 3. Developer API, Elixir side

### 3.1 `LiveSvelte.svelte/1`

```heex
<.svelte name="Counter" props={%{count: @count}} socket={@socket} />
```

Attributes (`lib/live_svelte.ex:21-66`):

| Attr | Type, default | Note |
|---|---|---|
| `name` | string, required | Path under `assets/svelte/` without extension |
| `props` | map, `%{}` | All data goes through here. Direct attributes are ignored, except streams |
| `socket` | map, `nil` | Needed for two things: to skip SSR on the connected mount, and to enable diffing (`:73`, `:83`) |
| `id`, `key` | string, any | See 5.6 |
| `class` | string | Set on the wrapper once; later changes are ignored, see 7.2 |
| `ssr`, `diff` | boolean, `true` | |
| `:inner_block`, `:loading`, any named slot | | |

**There is no compile-time checking at all.** `LiveSvelte.DynamicSlots` overrides Phoenix's generated `__components__/0` to return `%{}` (`lib/dynamic_slots.ex:19-23`). It does this to silence "undefined slot" warnings (#52, PR #196). The side effect is that the declared `attr`s are dead code. `<.svelte nam={1} porps={2} />` compiles with no warning, while the same mistake on a normal component warns twice. `[RUN]` The error then appears at runtime as a `KeyError`.

**There is also no check that the component exists.** A wrong `name` fails in the browser with `Unable to find X component.` (`hooks.svelte.js:108`), or in SSR with `Unknown component: X` (`render.ts:41`).

`LiveSvelte.render/1` still exists as a deprecated alias that warns at runtime (`live_svelte.ex:167-174`).

### 3.2 The `~V` sigil

```elixir
def render(assigns) do
  ~V"""
  <script>
    let { number = 5 } = $props()
    let other = $state(1)
  </script>
  <p>{number + other}</p>
  <button phx-click="increment">server</button>
  <button onclick={() => other += 1}>client</button>
  """
end
```

**How it compiles** (`lib/live_svelte.ex:523-542`). The whole implementation is 18 lines:

1. During macro expansion it writes the raw string to `./assets/svelte/_build/#{__CALLER__.module}.svelte`.
2. It returns a `~H` that renders `<LiveSvelte.svelte name="_build/Elixir.MyApp.FooLive" ...>`.
3. Vite picks up the file as a normal component, because the discovery walk includes `_build` (`vite_plugin.js:39-51`).

The compiler never looks inside the string. It does no Svelte parsing, no check of `$props()` names against assigns, and no source mapping.

**How it reads assigns.** It passes *every* socket assign as a prop, minus a small reserved list (`live_svelte.ex:498-513`). Options go in a magic assign, `svelte_opts: %{ssr: false, class: "..."}` (`:537-538`).

**What goes wrong:**

| Problem | Evidence |
|---|---|
| **Unchanged assigns are deleted on the first update.** `get_props/1` returns only the *changed* keys on update (`:501-513`). The diff then sees the other keys as removed and emits `remove` ops. With assigns `count` and `secret_token`, changing `count` sent `[["replace","/count",2],["remove","/secret_token"]]`. The client runs `delete state.secret_token` (`jsonPatch.js:126-128`) | `[RUN]` |
| **A LiveView with a stream crashes at mount.** `:streams` is an assign, so it is JSON-encoded, and `%LiveStream{}` holds a function: `{:unsupported_type, #Function<...LiveStream.new/4>}` | `[RUN]` |
| **Every assign goes to the browser**, including tokens and `current_user` | `[RUN]`; reported in #184, open since 2025-07 |
| **Generated files go missing.** The file write is a compile side effect with no `@external_resource`. Mix sees no source change, so deleting `_build/` or switching branch does not bring the file back | #69, open since 2023-08, 10 comments; a reporter called it "the worst bug". Fix proposed in PR #217 (open) |
| **One template per module.** The file name is only the module name, so a second `~V` in the module overwrites the first | `[CODE]` `:525` |
| **Relative path.** `./assets/svelte` depends on the current directory, so an umbrella app breaks | `[CODE]` `:525` |
| **No editor support.** The language server cannot see Svelte inside an Elixir string | #112, D#33. The README ships only a Neovim highlighting snippet (`README.md:622+`) |
| **No Elixir in the template.** `phx-click={JS.dispatch(...)}`, `~p`, and function components are not available | D#46, D#42 |

The one example and its two tests use a single assign (`example_project/lib/example_web/live/live_sigil.ex:49`), so the suite cannot see the first two bugs. The first bug is a 0.18 regression: the older client merged the partial map into existing state, which was harmless.

**What people like about it.** One file per screen, client and server state in one place, and `phx-click` still works. The original discussion (D#33) had 16 comments and real excitement. The idea has demand. This implementation of it does not hold up.

### 3.3 `use LiveSvelte.Components`

```elixir
use LiveSvelte.Components      # in html_helpers
```
```heex
<.Counter count={@count} socket={@socket} />
```

At compile time it globs `./assets/svelte/*.svelte` and defines one function per file in the *calling* module (`lib/components.ex:9-59`). This is the most natural-looking API in the library, and its limits are instructive:

- Only top-level files. The API guide claims `forms/UserForm.svelte` becomes `<.forms_UserForm>` (`guides/api_reference.md`, `LiveSvelte.Components`), but the glob is not recursive (`components.ex:20-22`).
- No `@external_resource` or `__mix_recompile__?`, so a new `.svelte` file does not trigger recompilation. `[CODE]`
- No prop declarations, so no checks and no completion.
- Used from `html_helpers`, it injects N functions into every web module.
- `:diff`, `:key`, and `:id` are not forwarded as attributes. They become props (`components.ex:33-36`).

### 3.4 Encoding: `LiveSvelte.Encoder` and `LiveSvelte.JSON`

```elixir
defmodule User do
  @derive {LiveSvelte.Encoder, only: [:id, :name]}
  defstruct [:id, :name, :password_hash]
end
```

- `LiveSvelte.Encoder` is a protocol that turns terms into plain maps (`lib/live_svelte/encoder.ex:1-33`). It has built-in implementations for dates, `Phoenix.HTML.Form`, `Ecto.Changeset`, `UploadConfig`, and `UploadEntry`.
- `LiveSvelte.JSON.encode!/1` runs the encoder, stringifies keys, and calls Erlang's `:json` (`lib/live_svelte/json.ex:49-55`).
- `LiveSvelte.JSON.prepare/1` does the same without the final encode, for the SSR paths (`json.ex:83-87`).
- `config :live_svelte, json_library: Jason` swaps the last step only (`live_svelte.ex:410-422`).

`@fallback_to_any true` (`encoder.ex:28`) means a struct with no `@derive` is encoded *with all fields*. See 7.1.

### 3.5 Other modules

| Module | Public surface | Note |
|---|---|---|
| `LiveSvelte.SSR` | behaviour, `render/3` | Pluggable through `:ssr_module` (`ssr.ex:55-65`) |
| `LiveSvelte.SSR.NodeJS` | `setup_env!/0`, `server_path/0` | `ssr/node_js.ex:30`, `:76` |
| `LiveSvelte.SSR.ViteJS` | `render/3`, `vite_path/1` | `ssr/vite_js.ex:27`, `:83` |
| `LiveSvelte.Reload` | `vite_assets/1` | For apps without `phoenix_vite` (`reload.ex:28`) |
| `LiveSvelte.Test` | `get_svelte/1,2` | See 5.12 |
| `Mix.Tasks.LiveSvelte.Install` | `mix igniter.install live_svelte [--bun]` | See 5.13 |

### 3.6 Config keys

| Key | Real default | Read at | Note |
|---|---|---|---|
| `:ssr` | `true` | `live_svelte.ex:74` | |
| `:ssr_module` | `SSR.NodeJS` | `ssr.ex:59` | |
| `:ssr_filepath` | `"./svelte/server.mjs"` | `node_js.ex:51` | |
| `:ssr_node_env` | `nil` | `node_js.ex:31` | |
| `:otp_app` | inferred | `node_js.ex:81` | |
| `:json_library` | `LiveSvelte.JSON` | `live_svelte.ex:411` | |
| `:enable_props_diff` | `true` | `live_svelte.ex:231` | |
| `:vite_host` | `nil`, raises if unset | `vite_js.ex:84`, `reload.ex:29` | Docs say `"http://localhost:5173"` (`guides/configuration.md:17`) |
| `:gettext_backend` | **never read** | nowhere in `lib/` | Documented in three guides |

All keys are read at runtime with `Application.get_env`.

---

## 4. Developer API, JS side

Exports are in `assets/js/live_svelte/index.ts:1-21`, plus the Vite plugin at `live_svelte/vitePlugin`.

### 4.1 Wiring

```js
import { getHooks } from "live_svelte"
import Components from "virtual:live-svelte-components"
new LiveSocket("/live", Socket, { hooks: { ...getHooks(Components), ...myHooks } })
```
```js
// assets/js/server.mjs
import { getRender } from "live_svelte"
import Components from "virtual:live-svelte-components"
export const render = getRender(Components)
```

`getHooks` returns one hook, `SvelteHook`, for all components (`hooks.svelte.js:96-164`). Both entry points sit in the same barrel file. That caused real breakage in the esbuild era: client bundles pulled in `svelte/server`, which imports `node:crypto` (#198, #192). Separate `/client` and `/server` entry points would have prevented it.

### 4.2 Access to LiveView: the `live` prop versus context

There have been three generations of this API:

| Version | API | Why it changed |
|---|---|---|
| 0.4 to 0.10 | `export let pushEvent`, `export let pushEventTo` | Each new hook method needed another prop |
| 0.11 (2023-08) | `export let live; live.pushEvent(...)` | Svelte warns about unknown props unless the component declares both (PR #65) |
| 0.18 (2026) | `const { pushEvent } = useLiveSvelte()` through context; `live` still passed | Nested components should not need prop drilling |

```svelte
<script>
  import { useLiveSvelte, useLiveEvent, useLiveConnection, useLiveNavigation } from "live_svelte"
  const { pushEvent, pushEventTo, live } = useLiveSvelte()
  useLiveEvent("flash", (payload) => console.log(payload))
  const conn = useLiveConnection()
</script>
{#if !conn.connected}Reconnecting…{/if}
```

The context design was proposed in 2023 by `vonagam` in PR #70 ("Props should be data, interface code should be accessed as a library", said the maintainer there). It stalled for more than two years because the Node SSR runner could only load CommonJS, and PR #70 is still open. The lesson: **the SSR runtime choice blocked an unrelated API improvement.**

Passing `live` as a prop still has costs. It occupies a prop name, it is reassigned on every update (`hooks.svelte.js:79`), and it exposes the raw hook including `el`.

During SSR the composables return no-ops instead of throwing (`composables.ts:62-68`, `:101`, `:165`). This is a good choice, and it answers a long list of old "undefined during SSR" issues such as #80.

### 4.3 Composables

| Export | Signature (from code) | Note |
|---|---|---|
| `useLiveSvelte()` | `{live, pushEvent, pushEventTo}` | `composables.ts:60` |
| `useLiveEvent(event, cb)` | void; removes the handler in `onDestroy` | `composables.ts:98-106` |
| `useLiveConnection()` | `{connected}` getter | `composables.ts:126-137` |
| `useLiveNavigation()` | `{patch, navigate}`; `patch` also accepts a query object | `composables.ts:162-191`. Calls `liveSocket.pushHistoryPatch` and `historyRedirect`, which are internal |
| `Link` | `<Link patch="/x">`, `navigate`, `href`, `replace` | `Link.svelte:35-43`. Uses the `data-phx-link` attributes, so LiveView's own click handler does the work |
| `useEventReply(event, opts)` | `{data, isLoading, execute, cancel}` | `useEventReply.ts:69`. Options: `defaultValue`, `updateData`, `timeout` |
| `useLiveForm(form, opts)` | `{field, fieldArray, submit, reset, sync, isValid, isDirty, isTouched, isValidating, submitCount}` | `useLiveForm.ts:190` |
| `useLiveUpload(config, opts)` | `{entries, progress, valid, showFilePicker, addFiles, submit, cancel, clear, sync}` | `useLiveUpload.ts:121` |

```svelte
<script lang="ts">
  import { useLiveForm } from "live_svelte"
  let { form: serverForm } = $props()
  const f = useLiveForm(serverForm, { changeEvent: "validate", submitEvent: "submit" })
  $effect(() => { f.sync(serverForm) })
  const name = f.field("name")
</script>
<input {...$name.attrs} />
{#if $name.errorMessage}<p>{$name.errorMessage}</p>{/if}
```

`useEventReply`, `useLiveForm`, and `useLiveUpload` use **Svelte 4 stores, not runes**. The stated reason is that stores compile in plain `.ts` under Vitest without the Svelte plugin (`useLiveForm.ts:5-7`). Test convenience leaked into the public API. As a result users must write `$effect(() => f.sync(serverForm))` by hand, and `useLiveConnection` returns a getter while its siblings return stores.

### 4.4 Vite plugin

```js
import liveSveltePlugin from "live_svelte/vitePlugin"
liveSveltePlugin({ components: ["./svelte/**/*.svelte"], entrypoint: "./js/server.mjs", path: "/ssr_render" })
```

| Capability | Where |
|---|---|
| `virtual:live-svelte-components` name-to-component map | `vite_plugin.js:198-208`, `:61-75` |
| Watch for added or deleted `.svelte` files, then full reload | `:251-265`, `:181-189` |
| Dev SSR endpoint through `ssrLoadModule` | `:267-286` |
| Turn `.ex`/`.heex` changes into JS/CSS updates | `:210-241` |
| Exit when stdin closes, so Vite dies with the BEAM | `:246-247` |

---

## 5. Architecture and data flow

### 5.1 One prop change, end to end

`{:noreply, assign(socket, count: 2)}` with `<.svelte name="Counter" props={%{count: @count}} socket={@socket} />`:

| # | Where | What happens |
|---|---|---|
| 1 | LiveView | Marks `:count` changed, re-renders the dynamic part that holds `<.svelte>` |
| 2 | `svelte/1`, `live_svelte.ex:71-75` | Works out `init`, `dead`, `use_diff` |
| 3 | `key_based_id/4`, `:431-444` | Computes the DOM id, maybe through the process-dict counter |
| 4 | `:82-88` | Reads previous props from `__changed__[:props]`, else from `Process.get({:live_svelte_prev_props, id})` |
| 5 | `props_for_payload/5`, `:198-228` | Builds a map of **changed top-level keys with full values**, and stores the new props in the process dictionary |
| 6 | `calculate_props_diff/2`, `:255-296` | Per key: `add`, `remove`, `replace`, or `Jsonpatch.diff` for maps and lists. Prepends a random `test` op |
| 7 | `json/1`, `:410-422` | Encoder, key stringify, `:json.encode`, then HEEx attribute escaping |
| 8 | wire | LiveView diff with eight or more dynamic parts of the wrapper |
| 9 | LV `dom_patch.js:332-343` | `phx-update="ignore"`: merges only `data-*` attributes and returns early |
| 10 | LV `view.js:620-632` | Calls `updated` only if the `dataset` differs |
| 11 | `update_state`, `hooks.svelte.js:58-94` | `applyPatch(state, diff)`; or, if the diff is empty, merges `data-props` |
| 12 | `applyOperation`, `jsonPatch.js:48-160` | `state.count = 2` on the `$state` proxy |
| 13 | Svelte | Re-runs only the text binding that reads `count` |

The random value in step 6 exists because of step 10. Two identical patches in a row, such as appending the same item twice, would leave the dataset unchanged, and LiveView would then not call the hook (`live_svelte.ex:294`).

### 5.2 Encoding, diffing, and the wire

**The three "tiers"** (`guides/configuration.md`, "Props Diffing"):

1. Changed top-level keys only.
2. JSON Patch inside each changed key.
3. List items matched by `id` through `object_hash` (`live_svelte.ex:407-408`).

**The wire cost.** Step 5's map goes to `data-props`. Step 6's patch goes to `data-props-diff`. Both are always sent (`live_svelte.ex:145-146`). The client reads `data-props` only when the patch is empty (`hooks.svelte.js:63-75`). So on a normal update, the bigger attribute is pure waste.

Measured with 200 rows of `%{id, name, price, done}`, by calling `Phoenix.LiveView.Diff.render/4` directly. `[RUN]`

| Update | LiveView diff size |
|---|---|
| Mount | 22,672 bytes |
| Flip `done` on one row | **22,405 bytes** |
| Change an unrelated string prop | 342 bytes |
| Only the wrapper `class` changes | 226 bytes |

| For the one-row change | Size |
|---|---|
| Patch as plain JSON | 55 bytes |
| Changed prop as plain JSON | 12,086 bytes |
| The same after HTML attribute escaping | 22,096 bytes |

The second fact here matters as well: **HTML attributes make JSON about 1.8 times bigger**, because each `"` becomes `&quot;`.

**The function component also defeats LiveView's change tracking.** `svelte/1` assigns computed values into a fresh `assigns` on each call (`:127-136`), so the id, slots, and all `data-*` parts are re-sent even when equal. In the slot test, changing a one-letter `label` prop re-sent a 300-byte slot body in base64: 787 bytes in total. `[RUN]`

**Diff quality limits:**

- `object_hash/1` matches only the atom key `:id`. String-keyed maps fall back to index matching. `[RUN]`
- There is no `move`. Reordering `[1,2,3]` to `[3,1,2]` gave three `remove` ops and three `add` ops with full values. `[RUN]`
- Top-level paths are not escaped (`"/#{k}"`, `:270-288`). A prop key `"a/b"` gives the path `/a/b`, which points at the wrong place. `[RUN]`

**`live_json` (0.9 to 0.17.4), and why it was removed.** It answered #39, "it sends the whole props for the todo list". Users added the separate `live_json` package, pushed data with it, and used a second attribute, `live_json_props`. The data arrived through `push_event`, was patched into `window[name]`, and the hook listened for `${name}_initialized` and `${name}_patched` window events (commit `079ed51`, `assets/js/live_svelte/hooks.svelte.js`; `lib/live_json.ex`). Problems:

- A second API and a second dependency, whose last release was 2023-03-12 (hex.pm).
- Global `window` names, shared by the whole page.
- Window listeners that were never removed.
- It was the example that broke in both Svelte 5 migrations (#192, PR #156 comments).

It was dropped in 0.18 in favour of built-in diffing (`CHANGELOG.md`, 0.18.0-rc0). One thing was lost in the trade: because `live_json` used `push_event`, its patches really did replace the payload and did not travel in DOM attributes. The upgrade guide says "payloads remain optimized — only changed values are sent over the wire" (`guides/upgrade_guide.md:295-297`). The numbers above contradict this for lists and nested maps.

### 5.3 Patches in DOM attributes can be lost

This is the most important design finding in this report.

LiveView does not promise to call `updated()` once per server render. While an element is locked waiting for an event acknowledgement, LiveView applies patches to a *hidden clone* of its subtree. On acknowledgement it morphs the clone onto the real DOM once (LV `dom_patch.js:351-380`, `element_ref.js:101-127`). Attributes are state, so the last value wins. Patches are deltas, so all but the last are lost.

I ran the real `SvelteHook` and `jsonPatch.js` against LiveView 1.1.25's own client code. The component sat inside `<form phx-change>`, and two updates arrived while the form was locked: `[RUN]`

```
server list:  a b c d e
client list:  a b c   e      <- "d" is gone, with no error or warning
```

- **When it happens:** an ancestor of the component is locked, and two or more server renders arrive before the acknowledgement. A `phx-change` form that wraps a component, plus a PubSub or timer update, is enough.
- **When it does not happen:** the component's own `pushEvent` locks only its own element, and LiveView checks `phx-update="ignore"` before the lock branch. The same test passed there. `[RUN]`
- **Streams have the same exposure**, even with `diff={false}`, because stream ops are always deltas (`hooks.svelte.js:87-93`).
- **It does not heal.** Later patches address the wrong index until a full payload arrives, for example after a reconnect.

No issue reports this. I found no test for it either. INFERRED: any library that puts deltas in `data-*` attributes shares this bug.

### 5.4 SSR

**Pipeline** (`live_svelte.ex:114-123`):

```
dead render -> SSR.render/3 (telemetry span) -> ssr_module.render/3
  prod: NodeJS.call!({"./svelte/server.mjs","render"}, [name, props, slots], esm: true)
  dev:  POST http://localhost:5173/ssr_render
-> %{"head","html","css"} -> inlined in the wrapper div, data-ssr set
```

SSR runs only when the render is both `init` and `dead`. Before 0.12 it ran twice per page and again on each live navigation (#73). That is why `socket={@socket}` became an attribute (PR #74).

**The Node pool** is `revelrylabs/elixir-nodejs`: a supervisor with a poolboy pool, 4 workers by default, a 30-second timeout, and one JSON line per call over stdio (`deps/nodejs/lib/nodejs/supervisor.ex`, `worker.ex`, version 3.1.3). The installer adds it to `application.ex` only when `ssr_module` is the Node module (`live_svelte.install.ex:446-461`).

**Hydration never happens inside a LiveView.** `[RUN]`

1. The dead render writes `data-ssr`.
2. The connected render has no SSR result, so it omits `data-ssr` (`:115`, `:149`).
3. On join, LiveView merges `data-*` attributes into the ignored element, and this *removes* `data-ssr` (LV `dom.js:556-575`).
4. `mounted()` runs after the join patch. It sees no `data-ssr`, clears the server HTML, and mounts from scratch (`hooks.svelte.js:114-118`).

I checked DOM node identity. In a LiveView the server-rendered node was thrown away; in a dead view it was reused. The guide says the hook "hydrates the existing DOM" (`guides/ssr.md`, step 4). The practical effect is that SSR gives a first paint, then a full rebuild. This fits the persistent "flash" reports in #125 (14 comments).

**Failure modes:**

| Failure | Behaviour | Evidence |
|---|---|---|
| Component throws during SSR in production | `NodeJS.Error` is not rescued, so **the whole page returns a 500** | `[RUN]`; `live_svelte.ex:116-122` rescues only `NotConfigured` |
| Component throws during SSR in dev (Vite) | Error is raised as `NotConfigured`, rescued, and **dropped without a log line** | `[RUN]`; `vite_js.ex:38-53` |
| Vite is not running | Same silent fallback; documented as intended | `guides/ssr.md` |
| `nil` prop under SSR | Rendered as the text `null` | #219; fixed at HEAD by PR #216, not yet released |
| Component uses `window` or `localStorage` | Throws, so 500 in production | #77, #139, #155 |
| New component not in the SSR bundle | `Unknown component` until rebuild | `guides/troubleshooting.md` |
| Bundle stale in `_build` | `mix compile` must run after `mix assets.build` | `guides/troubleshooting.md` |

The dev/prod difference is the worst possible pairing: dev hides the error and production crashes on it.

**`<script>` around the head.** The template emits `<script><%= raw(@ssr_render["head"]) %></script>` (`live_svelte.ex:139-141`). Svelte's `head` is HTML, for example `<style id="svelte-...">`. So the browser gets HTML inside a script tag, which is a syntax error. `[RUN]` for the output; #173 reports "a syntax error when using `<style>`". The same head is emitted again inside the div at `:156`. With no head, an empty `<script>` still sits before every component, which breaks `:first-child` selectors and strict CSP.

**The memory leak (#133, open 26 months, 14 comments).** Root cause, found by `timmywil`: `elixir-nodejs` deletes its `require` cache on every call unless `NODE_ENV=production`, and a Phoenix release does not set `NODE_ENV`. Each render re-evaluated the whole bundle.

| 500 renders, one worker | RSS after | Wall time |
|---|---|---|
| `NODE_ENV` unset | 461 MB (from 55 MB) | 765 ms |
| `NODE_ENV=production` | 68 MB, flat | 82 ms |

Source: https://github.com/woutdp/live_svelte/issues/133#issuecomment-4897800487. These are the reporter's numbers; I did not reproduce them. 0.18 fixed the cause by loading an ESM bundle (`node_js.ex:54-57`).

**Speed reports from users** (none reproduced by me):

| Claim | Source |
|---|---|
| About 8 ms per component in production, 20 to 40 ms in dev, sequential, so 10 components cost 80 ms | #36, the maintainer, still open |
| 1 ms round trip over a Unix socket; about 0.1 ms is the render itself, the rest is serialisation | #36, `voughtdq` |
| 2,000 concurrent renders: Deno through `deno_rider` 30,532 ops/s; Node with 4 to 16 workers 2,829 to 3,651 ops/s. Memory: 231 MB against 383 MB for 8 Node workers | PR #212, open; the author says to take it "with a grain of salt" |

**How users turn it off.** Four ways exist: leave out `NodeJS.Supervisor`; `config :live_svelte, ssr: false` (added in 0.14 for #144); `ssr={false}` per component; and `svelte_opts` for `~V` (#47). 18 of 125 issues contain advice or reports about disabling SSR. The maintainer disabled it in his own product because of leaks (PR #70, comment 1675570440), and so did the Sequin team (#133, `acco`).

### 5.5 Slots

1. **Server:** all slot assigns are found by their `__slot__` key, rendered to a string, and base64-encoded into `data-slots` (`slots.ex:22-24`, `:30-57`, `live_svelte.ex:150`).
2. **Client:** each slot is decoded, put in a `<div>`, and turned into a Svelte snippet with `createRawSnippet`. The default slot becomes `children` (`hooks.svelte.js:11-30`).
3. **SSR:** the same, without the `<div>` (`render.ts:29-37`).

**Does slot content stay live?** The HTML does update, but badly:

| Behaviour | Evidence |
|---|---|
| On *every* update of the component, all slots get new snippets, so the slot DOM is destroyed and rebuilt. An `<input>` in a slot lost its typed text when an unrelated prop changed and the slot HTML was identical | `[RUN]`, `hooks.svelte.js:77-78` |
| A slot removed on the server stays on screen | `[RUN]`; the loop only adds keys |
| `phx-click` in slot HTML works, because LiveView delegates clicks | `[CODE]` |
| Hooks, nested LiveViews, LiveComponents, and other `<.svelte>` components inside a slot do not work. LiveView never patches inside the ignored div | README "One limitation is that you can't slot other Svelte components" |
| Nesting grows quickly, because base64 of base64 is sent at each level: one level is 348 bytes, four levels are 2,196 bytes with the same leaf | `[RUN]`; reported in #101 as "exponential growth" |
| The extra `<div>` surprises people and breaks layouts | #175; it is forced by `createRawSnippet`, which needs one root element |

The maintainer's repeated advice has been not to rely on slots (#90, #101, D#122).

### 5.6 Component identity

`phx-hook` needs a stable DOM id. This took three attempts in one month: 0.17.0 broke it (#200, "Svelte components disappearing"), and 0.17.3 and 0.17.4 tried to fix it.

Current rule: explicit `id`, then `name-key`, then `name-<props.id | key | index | idx>`, then a counter in the process dictionary (`live_svelte.ex:424-496`).

**The counter is still wrong.** It guesses that "a new render has started" when the number of counted components reaches last render's total (`:461-482`). LiveView skips components whose assigns did not change, so the totals differ. In a real LiveView with `Alpha` and `Beta`, where only `Beta`'s assign changes: `[RUN]`

```
mount      ["Alpha", "Beta"]
after b=2  ["Alpha", "Beta"]
after b=3  ["Alpha", "Beta-1"]
after b=4  ["Alpha", "Beta"]
after b=5  ["Alpha", "Beta-1"]
```

A changed id makes LiveView replace the element, so the component remounts. Feeding the same id change through LiveView's client code reset a local `$state` counter from 1 to 0. `[RUN]` This is the default behaviour for any page with two components that have no `id`-like prop, when they do not always change together.

The other automatic rule has its own trap. Two different lists that render the same component with the same `props.id` get duplicate DOM ids. The attribute docs admit it (`:33-35`).

### 5.7 Hook lifecycle

| Callback | What it does | Gap |
|---|---|---|
| `mounted` | Builds `$state`, mounts or hydrates, applies initial stream ops (`:100-133`) | Throws if the component is unknown, with no fallback UI |
| `updated` | `update_state` (`:135-137`) | |
| `disconnected` / `reconnected` | Flip `connectionState.connected` (`:144-154`) | |
| `destroyed` | Waits for the *next* `phx:page-loading-stop` window event, then unmounts (`:156-158`) | **If a component is removed by `:if`, it is not unmounted until the next navigation.** Timers, sockets, and `onDestroy` callbacks keep running `[RUN]` |

The delayed unmount is a compromise between a memory leak (#108: a user went from 200 MB to 5 GB in a week) and a visual flash during navigation (#19, #125, PR #134). The correct rule would be to delay only during navigation and unmount at once otherwise.

After a reconnect the server sends full props with an empty patch. The merge branch turns `null` into `undefined` (`hooks.svelte.js:72`), so a component with `let { opt = "DEFAULT" } = $props()` showed nothing for `null` at mount and `DEFAULT` after a rejoin. `[RUN]`

### 5.8 Svelte 4 to Svelte 5, and what a prop update costs

| | Svelte 4 (0.14.1) | Svelte 5 (0.15.0) | Now (0.18) |
|---|---|---|---|
| Mount | `new Component({target, props, hydrate})` | `mount`/`hydrate(Component, {target, props: state})` | same |
| Update | `instance.$set(getProps())` | `for key: state[key] = newProps[key]` | `applyPatch(state, diff)` |
| Hook file | `hooks.js` | `hooks.svelte.js`, compiled so `$state` works | same |
| Slots | Hand-written fake `$$slots` with `svelte/internal`-style lifecycle | `createRawSnippet` | same |

Sources: `v0.14.1` `assets/js/live_svelte/hooks.js`, `v0.15.0` `hooks.svelte.js`, and HEAD.

The trick that makes it work is one line. `let state = $state(getProps(this))` creates a deep reactive proxy, and that proxy is passed as `props` (`hooks.svelte.js:101-124`). Writing to the proxy later is a signal write.

**Does a changed prop re-render the whole component?** No. With a probe component that logged each binding evaluation: `[RUN]`

| Update | Bindings that re-ran |
|---|---|
| Patch `/items/1/name` in a 3-item keyed list | that one item |
| Patch `/label` | `label` only |
| Full payload (`diff={false}`), one item changed | all 3 items |

So the patch buys real client-side precision even though it does not save bandwidth.

**Mapping to Solid.** `$state` proxy corresponds to `createStore`. In-place patching corresponds to `setStore(produce(...))`. A full snapshot corresponds to `setStore(reconcile(next, { key: "id" }))`, where `reconcile` matches array items by `"id"` by default (https://docs.solidjs.com/reference/store-utilities/reconcile). There are two differences to plan for:

- Solid's `reconcile` gives fine-grained updates **from a full snapshot**. Svelte has no built-in equivalent, which is why live_svelte needs patches for precision, and why its own example hand-writes a 40-line reconciler to keep animations smooth (`example_project/assets/svelte/NotesApp.svelte:21-59`).
- INFERRED: Solid's `<For>` tracks rows by reference, while Svelte's `{#each x as i (i.id)}` tracks by key. A "remove all, add all" reorder patch gives new references, so `<For>` would rebuild every row. Gizzard needs `move` ops or `reconcile`.

**What the migration cost users.** `npm install` began to fetch Svelte 5 while the library still needed 4, so new installs crashed for months (#157, 8 comments; #124, 34 comments, the longest thread in the tracker). Later, minor Svelte 5 releases broke SSR twice, because the library relied on undocumented details: 5.39 made `render()` results lazy getters that JSON-encode to `{}` (#192, #195), and a later 5.x imported `node:crypto` (#198). These stayed broken from November 2025 to April 2026.

### 5.9 Streams

`svelte/1` scans its **own assigns** for `%LiveStream{}` (`live_svelte.ex:306-310`) and turns inserts and deletes into ops: `upsert`, `remove` by `$$dom_id`, `replace []` for reset, and `limit` (`:345-390`). The client finds rows by `__dom_id` (`jsonPatch.js:16-33`, `:80-107`). This keeps the server free of the full list, which is the point of streams.

```heex
<.svelte name="StreamDemo" items={@streams.items} socket={@socket} />
```

- This form works. `[RUN]` It is what the example project uses.
- **The form in the guide raises.** `guides/streams.md` shows `props={%{items: @streams.items}}` throughout. That puts the struct through the JSON encoder, which raises. `[RUN]`
- **Without `socket`, each insert wipes the list.** `dead` is then always true, so every update is treated as initial and starts with `["replace","/items",[]]` (`:73`, `:125`). `[RUN]` The docs say `socket` can be left out when `ssr={false}` (`guides/basic_usage.md`, the note on `socket`).

### 5.10 Forms

**Server.** `Phoenix.HTML.Form` becomes `%{name, values, errors, valid}`. Changesets are walked through nested embeds and associations (`encoder.ex:71-235`). This is the strongest part of the Elixir code.

**Client.** `useLiveForm` keeps its own copy of the values, debounces change events, and exposes field stores.

- **Overwrite race.** `isValidating` is set to `false` when the event is *sent*, not when the reply arrives (`useLiveForm.ts:242-248`). `sync` overwrites values whenever `isValidating` is false (`:501-506`). So if an older reply lands while a newer change is in flight, the user's text is replaced. I drove the composable directly: input `typed`, change pushed, then `sync` with the pre-reply form, and the input showed `old`. `[RUN]` It needs a round trip longer than the 300 ms debounce.
- The dirty baseline is never updated after a save (`:210-211`).
- Each keystroke deep-clones the whole form through JSON (`:299-303`).
- It assumes Ecto. There is no AshPhoenix support or mention.
- **The guide describes a different function.** See 7.3.

### 5.11 Uploads, navigation, shared state, errors

- **Uploads.** `useLiveUpload` creates a hidden `<form><input>` at mount, adds `data-phx-hook="Phoenix.LiveFileUpload"` and the `data-phx-*-refs` attributes by hand, and appends it to the hook element (`useLiveUpload.ts:154-211`). `cancel()` needs the user to handle an event named exactly `cancel-upload` (`:257-266`). `live.upload()` alone does not work, because it needs an existing live file input (#76, 12 comments).
- **Links with other methods.** No support for `method="delete"`, so log-out links need a workaround (#137, open).
- **Shared state.** Each component is a separate Svelte root. Users ask how to share state (#149, #71, #14, #12); the answer is a module-level store (`example_project/assets/svelte/sharedStore.ts`). The maintainer notes that this is unsafe with SSR, because the module is shared between requests (https://wout.space/notes/how-to-share-store-between-multiple-ssr-svelte-apps, linked in #149).
- **Client errors.** No error boundary, no reporting to the server.
- **Code splitting.** `buildModuleCode` emits static imports for every component (`vite_plugin.js:66-74`), so one heavy chart library reaches every page. Requested in #88 and D#57.

### 5.12 Testing

```elixir
{:ok, view, _} = live(conn, "/counter")
svelte = LiveSvelte.Test.get_svelte(view, name: "Counter")
assert svelte.props["count"] == 0
```

- Good error messages that list the available components (`test.ex:101-136`).
- **After an update, `props` is only the changed keys**, because it reads `data-props` (`test.ex:68`) and ignores `data-props-diff`. An assertion on an unchanged prop fails.
- `handlers` is always `%{}` (`test.ex:83-85`), a leftover from the live_vue code it came from.
- No way to fire an event "from" the component. The guide says to unwrap the view and call `render_click` (`guides/testing.md`). D#160 shows users asking for this.

### 5.13 Installer, HMR, deployment

- **Installer.** `mix igniter.install live_svelte` runs `phoenix_vite.install`, then patches config, `app.js`, `vite.config.mjs`, `package.json`, `application.ex`, `mix.exs`, and the router, and adds a demo page (`live_svelte.install.ex:45-63`). It is most of what #97, #25, and #193 asked for. But JS files *and* `mix.exs`, `application.ex`, and `router.ex` are edited with `String.replace` on exact text. If the text is not there, almost every step does nothing and says nothing. Only the home-page step warns (`:530-536`).
- **HMR.** Vite handles `.svelte` edits. Adding or deleting a component does a full page reload (`vite_plugin.js:186`).
- **Deployment.** Build client, build SSR, `mix compile`, release, with Node 19+ in the runtime image (`guides/deployment.md`).

---

## 6. What is excellent

| Adopt | Why | Where |
|---|---|---|
| **One reactive root per island, mutated in place** | Gives per-binding updates with about ten lines of glue. Solid stores do the same | `hooks.svelte.js:101-126`, `:58-93` |
| **Server value to LiveView hook to context** | Any nested component can reach the server without prop drilling | `hooks.svelte.js:123`, `composables.ts:60-76` |
| **Composables that are inert during SSR** | Removes a whole class of "undefined on the server" bugs | `composables.ts:62-68`, `:101`, `:128-131`, `:165` |
| **Connection state as a reactive value** | Tiny, and nobody has to write a hook for a "Reconnecting" banner | `hooks.svelte.js:144-154` |
| **Streams become keyed array ops** | Keeps server memory flat and gives the client a normal array | `live_svelte.ex:345-390`, `jsonPatch.js:80-107` |
| **Encoder protocol with `only:` / `except:`** | Right place for an allowlist; clear `ArgumentError` on a bad key | `encoder.ex:356-409` |
| **Form and changeset encoding** | Handles nested embeds, associations, and error interpolation | `encoder.ex:107-235` |
| **`virtual:` module for discovery** | No glob plugins, works for client and SSR, sees new files | `vite_plugin.js:61-75`, `:198-265` |
| **Dev SSR through the Vite server** | No rebuild step, and no Node pool in dev | `vite_plugin.js:267-286`, `vite_js.ex` |
| **SSR as a behaviour plus telemetry** | People have plugged in Bun and Deno without a fork (#36, #81, PR #212) | `ssr.ex:55-65` |
| **`:loading` slot** | Server-rendered placeholder, a contribution from a production user | `live_svelte.ex:64-66`, #166, PR #171 |
| **`Link` that sets LiveView's own attributes** | Uses LiveView's click handling instead of copying it | `Link.svelte:37-42` |
| **Dies with the BEAM** | No orphaned dev server | `vite_plugin.js:246-247` |
| **The component function macro as an idea** | `<.Counter count={@count} />` is what users asked for from the start (#17) | `components.ex:25-58` |

---

## 7. What is weak

### 7.1 Security

- **A struct with no `@derive` leaks every field.** `%User{password_hash: "SECRET"}` arrived in `data-props` in full. `[RUN]` The API guide says the opposite: "Without `@derive`, passing a struct as a prop will raise an error" (`guides/api_reference.md`, `LiveSvelte.Encoder`). Before 0.17, Jason did raise (#123). The change that removed that friction also removed the guard (`encoder.ex:28`, `:370-378`).
- **Ash impact, INFERRED:** Ash resources are structs, so all public and private attributes, loaded calculations, and internal metadata would be sent by default.
- **Other structs encode as internals.** `Decimal` becomes `{"coef":1250,"exp":-2,"sign":1}`. `MapSet` becomes `{"map":{"1":[]}}`. An unloaded association becomes `{"__field__":...,"__owner__":...}`. `[RUN]` The code that would explain the unloaded association never runs, because the fallback means no `Protocol.UndefinedError` is raised (`encoder.ex:82-105`).
- **`~V` sends all assigns** (3.2, #184).
- **No CSP nonce** on the inline `<script>` and `<style>` (#102, open since 2024-01; PR #191 is open with tests).

### 7.2 Bugs at HEAD

| Bug | Section | Proof |
|---|---|---|
| Patches lost under a locked ancestor | 5.3 | `[RUN]` |
| `~V` drops unchanged assigns | 3.2 | `[RUN]` |
| `~V` crashes with streams | 3.2 | `[RUN]` |
| DOM id alternates with two components | 5.6 | `[RUN]` |
| No hydration in LiveViews | 5.4 | `[RUN]` |
| Full prop sent beside every patch | 5.2 | `[RUN]` |
| Not unmounted when removed by `:if` | 5.7 | `[RUN]` |
| Slot DOM rebuilt on every update; removed slots stay | 5.5 | `[RUN]` |
| Stream list wiped if `socket` is omitted | 5.9 | `[RUN]` |
| `null` becomes `undefined` after a rejoin | 5.7 | `[RUN]` |
| Dynamic `class` is never applied after mount, because LiveView merges only `data-*` on ignored elements | LV `dom.js:535-540` | `[RUN]` |
| Form input overwritten by an older reply | 5.10 | `[RUN]` |
| HTML inside `<script>` when SSR returns a head | 5.4 | `[RUN]` |
| `{:live_svelte_prev_props, id}` entries are never deleted, so a long-lived LiveView with many short-lived components grows. The dictionary also keeps the previous props alive | `live_svelte.ex:203`, `:223-225`; no `Process.delete` in `lib/` | `[CODE]` |

One pattern links many of these. `svelte/1` is a function component with no state of its own, so it **emulates state in the process dictionary**: previous props, id counters, and render-cycle detection. LiveView gives function components no render-cycle signal, so each emulation is a guess.

### 7.3 Documentation that does not match the code

This matters more than usual for Gizzard, because an AI agent will trust the guide.

| Guide says | Code does |
|---|---|
| `useLiveForm(() => form)`; `field("name").error`; `skills.append/prepend` | Takes the form object; `field()` returns a store with `errorMessage` and `attrs`; `add/remove/move` (`useLiveForm.ts:141-184`). The guide's example would fail at `deepClone(form.values)` |
| `debounceInMilliseconds` | `debounceInMiliseconds` (`useLiveForm.ts:108`) |
| `const { push } = useEventReply()` | `useEventReply(eventName)` returns `execute` (`useEventReply.ts:69`) |
| `measurements.duration_microseconds` | `duration` in native units (`ssr.ex:58-65`, `[RUN]`) |
| `[:live_svelte, :ssr, :render, :start]` (changelog) | `[:live_svelte, :ssr, :start]` |
| `import { liveSveltePlugin }` (`guides/configuration.md`) | Default export only (`vite_plugin.js:291`) |
| `config :live_svelte, gettext_backend:` | Never read |
| `props={%{items: @streams.items}}` | Raises |
| "Without `@derive`... will raise" | Encodes everything |
| Never wrap `<.svelte>` in a plain `<div>` (`guides/troubleshooting.md`, "Props Not Reactive") | No basis in the code |

### 7.4 What users complain about: all 125 issues, one theme each

I read every title and body, and the comments on about 95 of them, then gave each issue one primary theme. The split is a judgement; the totals sum to 125.

| Theme | Count | Share | Comments | Still open |
|---|---|---|---|---|
| **Setup and dev build toolchain** | 39 | 31% | 122 | #104, #151, #154 |
| **SSR** | 22 | 18% | 90 | #36, #219 |
| API ergonomics | 9 | 7% | 38 | |
| Slots and HEEx composition | 8 | 6% | 32 | #101 |
| Props, serialisation, secrets | 8 | 6% | 26 | #184 |
| Ecosystem, docs, project admin | 8 | 6% | 12 | #35 |
| Missing LiveView features (forms, uploads, streams, links, replies) | 7 | 6% | 25 | #137 |
| Lifecycle, remounting, leaks | 6 | 5% | 29 | #153 |
| `~V` sigil | 5 | 4% | 22 | #69 |
| Production deployment | 4 | 3% | 10 | #143 |
| Shared state between islands | 4 | 3% | 9 | |
| Svelte or LiveView version support | 3 | 2% | 43 | |
| CSP and i18n | 2 | 2% | 9 | #102, #120 |

**Setup, SSR, deployment, and version support together are 68 issues, 54%.** None of them is about the component model.

Inside those numbers:

- **esbuild.** 31 issues mention `esbuild` or `build.js`. Phoenix's packaged esbuild cannot run plugins, so the library copied a custom Node `build.js` into each app. From then on each app owned a file the library could not upgrade. esbuild 0.17 changed the watch API and broke it (#29, #53, #67, #154). Phoenix 1.8 moved the output folder, and several people met `unknown hook found for "SvelteHook"` (#173, #188; an earlier case is #85).
- **Vite.** People asked for it for two years, mainly for HMR and code splitting (#92, #117, #88, D#57, D#179). "Giving up vite was my main source of reluctance for trying live_svelte" (#92, `cibernox`). It shipped in 0.18.
- **Vite moved the pain rather than ending it.** The first installer release did not start (#209), and `optimizeDeps`, `noExternal`, `.mjs` naming, and the two-pass build are now the user's problem (`guides/upgrade_guide.md` has ten manual file edits).
- **npm steps fail quietly.** `package.json` was not created on Windows or on a dependency conflict, with no message (#75, #119, #140).
- **People leave over it.** One user moved to Ash TypeScript with a static SvelteKit app when the front end grew (#151, `nikfp`, 2026-09).
- **`Handling secret state` and `Jason.Encoder` errors** are the same problem from two sides: what crosses the boundary is not explicit (#184, #123, #113).

---

## 8. History and direction

| Version | Date | Change | Why |
|---|---|---|---|
| 0.4 to 0.5 | 2023-04 | First public release, `~V` sigil | Svelte Hack; idea from Surface (D#33) |
| 0.6 to 0.8 | 2023-05/06 | `render` renamed to `svelte`, `pushEventTo`, Components macro | Nouns for components (#48); direct attributes (#17) |
| 0.9 | 2023-07 | `live_json` | Whole props sent on each change (#39) |
| 0.11 | 2023-08 | `live` prop replaces `pushEvent` props; TypeScript types | Unknown-prop warnings (PR #65) |
| 0.12 | 2023-08 | `socket` attribute | SSR ran twice (#73) |
| 0.13 | 2024-01 | Destroy components; pluggable SSR | Memory leak (#108), PR #82 |
| 0.13.2 | 2024-05 | Delay destroy | Navigation flash (#125) |
| 0.15 | 2025-02 | **Svelte 5** | 34-comment thread (#124); waited on `esbuild-svelte` |
| 0.16 | 2025-04 | `:loading` slot | Blank first paint without SSR (#166) |
| 0.17.0 | 2026-01 | Erlang `:json`, OTP 27+, structs encode by default, auto ids | #197; broke component identity (#200) |
| 0.17.3, .4 | 2026-02 | Two id fixes | #200 |
| 0.18.0 | 2026-04 | **Vite only, esbuild and `live_json` removed**, props diff, streams, composables, installer | "Backported from live_vue" (`CHANGELOG.md`, 0.18.0-rc0) |

Dates before 2026 are from `CHANGELOG.md`; for 0.17.4 Hex shows 2026-02-20.

**Direction.** There is no roadmap: "There is no real roadmap but I'm definitely open to PR's introducing features that live_vue offers" (D#187, 2025-08). The project invented this family's pattern, and since 0.18 it follows live_vue. Open work to watch:

- PR #212: SSR on Deno embedded in the BEAM. The author reports almost a year in production.
- PR #217: `~V` artifact regeneration.
- PR #191: CSP nonce.
- PR #218: Playwright E2E, which would be the first CI that runs.
- #133: live_vue's author suggests collecting all components on a page and rendering them in one batch, and mentions QuickJS (QuickBEAM) as an SSR runtime with no Node.
- #120: a configurable `default_props` for i18n and similar, welcomed by the maintainer in 2025-06, not built. A third-party package fills the gap (`live_svelte_gettext`).

---

## 9. Ideas for Gizzard, ranked

### Tier 1: get these right before anything else

1. **Give each payload a version, and never trust a delta blindly.** Send `{base, version, ops}`. The hook applies ops only if `base` equals its current version; otherwise it asks for a snapshot. This turns silent divergence (5.3) into one extra round trip. Alternatively send deltas through `push_event`, which is not coalesced by DOM locks. UNVERIFIED: whether an `attach_hook(:after_render)` can do this cleanly. Test the locked-form case on day one; Appendix A has the recipe.

2. **Send the patch or the value, never both.** Choose by encoded size. Keep the snapshot for mount, rejoin, and resync. For the case in 5.2 this is 55 bytes instead of 22,405.

3. **Use Solid's `reconcile` as the default update, and patches as an optimisation.** `reconcile` gets fine-grained updates from a full value, which Svelte cannot do. A first version of Gizzard could send full changed props and still update one DOM node. Add patches for large lists after measuring.

4. **Encode by allowlist.** An unknown struct must raise, and the message must show the exact `@derive` line to add. For Ash resources, take public attributes from the resource definition instead of the struct. Handle `Decimal`, `MapSet`, `Ash.NotLoaded`, and `Ash.ForbiddenField` on purpose.

5. **Make identity explicit and checked at compile time.** A macro can derive a stable id from the call site (module, line, column) plus an optional `:key`, and can warn inside a `:for` with no key. Do not infer ids from render order or from props.

6. **Hydrate for real.** Put the SSR marker on the *inner* target, which LiveView never visits, not on the hook element. Hydrate with the props the server used for that HTML, then apply the connected props as a normal update. Assert DOM node identity in a test.

### Tier 2: the developer and agent experience

7. **Typed components from Solid source.** Users asked in the first month for `<.Counter count={@count} />` (#17). Read each component's prop types at build time and generate real function components with `attr` and `slot` declarations. This brings back the warnings that live_svelte had to switch off (3.1). Unknown component names become compile errors.

8. **If there is a Solid sigil, treat it as a compiler feature.** Pass only the assigns the template uses, and warn about unknown ones. Register the output with `@external_resource` and `__mix_recompile__?/0`. Name files by module and call site. Map errors back to the `.ex` line. LiveView's colocated JS and hooks are the platform's own answer to "extract source from a module" and should be examined first. The live_svelte experience (#69, #112, #184) shows that an 18-line version creates years of issues.

9. **Same SSR failure policy in dev and production.** Render the client-only fallback in both. In dev show the error loudly with source position. In production log it, emit telemetry, and do not crash the page.

10. **SSR optional, with no Node by default.** Nobody should install `nodejs` to render a button. Look at embedded runtimes (`deno_rider`, QuickBEAM), and render all components of a page in one batch rather than one call each (#36, #133). Any performance claim needs its own benchmark.

11. **Own the build glue; do not copy it into the app.** Keep the user's file to one plugin call. Everything in `vite.config.mjs` that live_svelte patches by string replacement should live inside the plugin's `config()` hook. Ship `mix gizzard.doctor` to check versions, hook registration, and bundle freshness. That targets the 31% group.

12. **Declare `solid-js` as a peer dependency, and split `/client`, `/server`, and `/vite` entry points.** This avoids #157, #59, #198, and #192.

13. **Docs that cannot drift.** Compile and run every guide snippet in CI. Section 7.3 shows what happens otherwise. For AI agents, wrong docs are worse than none. Also check that CI runs on the default branch.

### Tier 3: product gaps with proven demand

14. **Slots that stay live.** Update slot HTML only when it changes, and keep the node. A stronger idea is to render slot content as real LiveView-owned DOM outside the ignored subtree and move it into place. The portal support in LiveView 1.1 is worth a prototype. UNVERIFIED.

15. **Unmount at the right time:** at once when removed by a patch, delayed only during navigation.

16. **Forms built on `Phoenix.HTML.Form`, with first-class AshPhoenix support.** Track the acknowledgement of each change event, so an old reply never overwrites newer input. No manual `sync`.

17. **Code splitting by default.** Solid's `lazy` plus one dynamic import per component, with server-side preload hints (#88, D#57).

18. **Test helpers that see merged props** after updates, and that can send an event as the component would, with a check that `handle_event` exists (D#160).

19. **Shared props** such as locale, current user, and feature flags, defined once and available in context (#120). Inertia users know this pattern.

20. **CSP nonce from the start** (#102), and no stray `<script>` or wrapper elements.

21. **Optimistic updates.** Asked in #135 and answered with "set it locally, the server will overwrite it". Solid stores with versioned payloads could do this properly.

---

## Appendix A: how the RUN results were produced

All work happened in a scratch copy at `/tmp/ls`. The clone in `prior-art/` was not changed.

- **Elixir side.** `lib/` and `test/` at the pinned SHA, Elixir 1.19.5 on OTP 28, deps from `mix.lock`. Id, `~V`, and stream results come from small LiveViews driven by `Phoenix.LiveViewTest.live_isolated/2`. Byte counts come from `Phoenix.LiveView.Diff.render/4` plus `Jason.encode!/1`, before Phoenix channel framing and before any WebSocket compression.
- **JS side.** Vitest with jsdom and Svelte 5.63.0. The test loads the real `hooks.svelte.js` and `jsonPatch.js`, together with the real `View`, `LiveSocket`, and `DOMPatch` sources from `deps/phoenix_live_view/assets/js`. It joins with `view.onJoin(...)`, sends updates with `view.update(...)`, locks with `view.putRef(...)`, and acknowledges with `view.undoRefs(...)`.
- **Limits.** jsdom is not a browser. I did not run the Wallaby suite, a production Node pool, or the installer.

The core of the lost-patch test, which Gizzard can reuse:

```js
const [ref] = view.putRef([{ el: form, loading: true, lock: true }], "change", "change")
view.update({ 0: render({ diff: addItem("d") }) }, [])
view.update({ 0: render({ diff: addItem("e") }) }, [])
view.undoRefs(ref, "change")
// expect both "d" and "e"; live_svelte shows only "e"
```

Use a `ref` of 1 or more. `ElementRef` tests `lockRef` for truthiness, so ref 0 does not lock (LV `dom_patch.js:365-367`).

## Appendix B: not verified

- The performance and memory numbers in #36, #133, and PR #212 are the reporters' own.
- Behaviour of Ash resources, umbrella apps, and the installer on real projects was read from code, not run.
- Whether live_vue and live_react share the lost-patch bug belongs to those slices.
