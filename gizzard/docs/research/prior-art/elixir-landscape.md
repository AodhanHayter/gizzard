# Prior art: the Elixir-side landscape

Scope: what current Elixir, Phoenix LiveView and Ash give a library that embeds SolidJS components in LiveView, and what the four existing libraries leave unused.

## 0. Method, versions and pins

Versions come from the Hex API, SHAs from the GitHub API. Every upstream link below is a permalink to the pinned commit.

| Package | Version read | SHA |
|---|---|---|
| elixir | 1.20.5 (2026-10-29); 1.21.0-rc.0 for the preview | `4a28692668be`; rc `81a9e093662e` |
| phoenix_live_view | 1.2.18 (2026-12-15) | `27cc8be10e7a` |
| phoenix | 1.8.19 | `5cf7b8ec0c13` |
| ash / ash_phoenix | 3.42.1 / 2.3.27 | `008c6b54016d` / `105a201a1492` |
| ash_typescript / ash_rpc | 0.20.1 / 0.3.0 | `d255a4b222b6` / `ba8d8745df3a` |
| igniter / usage_rules / spark | 0.9.0 / 1.3.1 / 2.7.12 | `14cc2573181a` / `917123b6129d` / `bbc136295f43` |
| tidewave / ex_doc | 0.9.2 / 0.40.5 | `bf1f223f4897` / `cf6fea993f02` |
| phoenix_test / phoenix_test_playwright | 0.14.0 / 0.19.0 | `97ea76b7500b` / `c2a28f159112` |
| playwright_ex / wallaby / quickbeam | 1.66.0 / 0.31.0 / 0.11.3 | `77f59dd1e8f7` / `c3be343fce86` / `b403af2382b0` |
| nimble_options / ecto / gettext | 1.2.0 / 3.15.0 / 1.1.0 | `7e3f8737e80c` / `3476e19df6be` / `1b0d9e91fe55` |

Local clones, cited as `repo/path:LINE`:

| Clone | SHA |
|---|---|
| live_solidjs | `28643db64c241de335391ef3fe460a19a913f7f3` |
| live_vue | `b37993588bdf301982ec9ff68023e4b9e24f5e99` |
| live_react | `32b2bf3b711caf5d0e7601dd1de748c1e6f7310b` |
| live_svelte | `767b2d7c728c8ebd4eb870a233aa0cb0d16ad895` |

**Experiments.** Claims marked **[ran E*n*]** were executed on Elixir 1.20.4 / OTP 28 with in-memory modules. They used builds already on this machine, which are slightly older than the pinned source: LiveView 1.2.15, Ash 3.33.3, ash_phoenix 2.3.25. The matching source was re-read at the pinned version.

| Id | Question | Result |
|---|---|---|
| E1 | Does a macro that emits `attr` + `def` get LiveView's call-site checks? | Yes, all of them (§2.1) |
| E2 | Do typed event functions get type warnings from the 1.20 checker? | Yes, including through an inferred variable (§1.1) |
| E3 | Does the type checker see through HEEx attributes? | No (§1.1) |
| E4 | Can a third-party module be a HEEx `:type` macro component? | Yes, but the API is private (§2.7) |
| E5 | `JSON` vs Jason speed, and custom encoder functions | No meaningful difference on the payloads tried (§1.2) |
| E6 | What does an Ash record, page and form carry? | Private attributes, and a page that holds the actor (§5.3) |
| E7 | Can live_vue's encoder take an `AshPhoenix.Form`? | It raises; if derived, it sends the `ForbiddenField` struct (§5.1) |

---

## 1. Elixir 1.18 to 1.20, and 1.21-rc

### 1.1 The type system as it stands

| Release | What was added | Source |
|---|---|---|
| 1.18 | Checking of local and remote calls, pattern inference, "clause will never match" | [1.18 changelog](https://github.com/elixir-lang/elixir/blob/826e338c0f20a33e259f3e9022fca80daee3103a/CHANGELOG.md) |
| 1.19 | Protocol dispatch and implementation checks, anonymous function inference and checks | [1.19 changelog](https://github.com/elixir-lang/elixir/blob/2c30c92d547a5e4b30dbc0b518dd420c51902f76/CHANGELOG.md) |
| 1.20 | All language constructs; guard inference; whole-body inference; types across clauses; map key and domain typing; inference across dependencies | [1.20 changelog](https://github.com/elixir-lang/elixir/blob/baa66f9ab15d19d1937c541d12eb0e81542acba9/CHANGELOG.md) |
| 1.21-rc.0 | Mostly bug fixes and precision; refinement across `or` and through assigned conditions | [1.21 changelog](https://github.com/elixir-lang/elixir/blob/81a9e093662e21d5b8a7addf4f7a2764a5baaa90/CHANGELOG.md) |

Facts that constrain a library:

- **No user-written signatures yet.** Typed structs are the next milestone and function signatures the one after. Typespecs will be phased out of the language into a separate library ([elixir/gradual-set-theoretic-types.md:276-282](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/pages/references/gradual-set-theoretic-types.md?plain=1#L276-L282)).
- **Inference crosses dependencies, not project modules.** Types are inferred using the current module, the standard library and dependencies. Calls to other modules in the same project are assumed `dynamic()` during inference, then the whole project is checked with all types ([elixir/gradual-set-theoretic-types.md:234](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/pages/references/gradual-set-theoretic-types.md?plain=1#L234)). So **Gizzard's own guards and patterns become the types its users are checked against.**
- **It is best-effort.** It warns only where every combination of a type fails ([elixir/gradual-set-theoretic-types.md:236](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/pages/references/gradual-set-theoretic-types.md?plain=1#L236)).
- **`for` bodies are assumed to run at least once**, a documented false positive ([elixir/gradual-set-theoretic-types.md:244-258](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/pages/references/gradual-set-theoretic-types.md?plain=1#L244-L258)). Generated code should avoid relying on it.

What users get for free **[ran E2]**. This function is what a macro could generate from a declared server-to-client event:

```elixir
def push_saved(socket, %{id: id} = payload) when is_integer(id), do: ...

def ev3(socket, n), do: Ev.push_saved(socket, %{id: Integer.to_string(n)})
```

```text
warning: incompatible types given to Ev.push_saved/2:
    given types:       dynamic(), -dynamic(%{id: binary()})-
    but expected one of:  term(), %{..., id: integer()}
```

It also warned for `%{id: "abc"}` and for the misspelt key `%{idd: 1}`. It stayed silent for `%{id: params["id"]}`, whose type is unknown.

**The limit [ran E3].** `<Ev.card count={Integer.to_string(1)} />` against `def card(%{count: c}) when is_integer(c)` gave no warning. HEEx passes a function capture and an assigns map to `component/3` ([phoenix_live_view/tag_engine.ex:133-141](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/tag_engine.ex#L133-L141)). **Conclusion: put typed checks on plain functions (events, prop builders). For HEEx attributes, use LiveView's `attr` checks.**

### 1.2 `JSON` and `JSON.Encoder`

- Derive with `:only`, `:except` or everything. The docs warn against anything but `:only`, because new fields leak ([elixir/json.ex:8-28](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/json.ex#L8-L28)). Unknown fields raise at compile time ([elixir/json.ex:85-112](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/json.ex#L85-L112)).
- `Protocol.derive/3` covers structs you do not own ([elixir/json.ex:29-34](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/json.ex#L29-L34)).
- `encode!/2` takes a **recursive encoder function**, and the default is a public `protocol_encode/2` ([elixir/json.ex:520-560](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/json.ex#L520-L560)). A library can intercept values at any depth without a protocol of its own:

```elixir
def enc(%URI{} = u, enc), do: enc.(URI.to_string(u), enc)
def enc(other, enc), do: JSON.protocol_encode(other, enc)
JSON.encode!(%{u: URI.parse("https://x.dev/a")}, &enc/2)   #=> {"u":"https://x.dev/a"}
```

- **No `<` escaping.** `JSON.encode!("</script><!--")` returns the text unchanged; Jason with `escape: :html_safe` escapes it **[ran E5]**. HEEx escapes attribute values, but JSON written inside a `<script>` element needs its own escaping.
- **Tuples raise** `Protocol.UndefinedError` **[ran E5]**.
- **Security.** 1.20.5 fixed an integer decoding issue, CVE-2026-115274 ([1.20 changelog](https://github.com/elixir-lang/elixir/blob/baa66f9ab15d19d1937c541d12eb0e81542acba9/CHANGELOG.md)). Require `>= 1.20.5`, not just `~> 1.20`.

**Performance vs Jason [ran E5].** Median of 200 runs, second round, garbage collected before each run, output equality checked. Protocols were *not* consolidated, so production numbers will differ:

| Payload | `JSON` | `JSON` + custom function | Jason 1.4.5 | Jason `:html_safe` |
|---|---|---|---|---|
| 20 rows, 3 KB | 18 µs | 19 µs | 21 µs | 22 µs |
| 2,000 rows, 317 KB | 3.30 ms | 3.31 ms | 3.43 ms | 3.48 ms |

At 2,000 rows the spread (about 3.0 to 4.0 ms) is wider than the gap. Choose `JSON` to drop a dependency and gain the encoder function, not for speed.

**Trap.** `push_event` payloads are encoded by Phoenix's socket serializer, which uses `Phoenix.json_library()`, default `Jason` ([phoenix/phoenix.ex:58-60](https://github.com/phoenixframework/phoenix/blob/5cf7b8ec0c136204e287a5df77ca2878f9a8556b/lib/phoenix.ex#L58-L60)). Gizzard's encoder never sees them. Gizzard must turn payloads into plain JSON-safe terms *before* calling `push_event`.

### 1.3 Compiler hooks and diagnostics

| Feature | Use in a library | Source |
|---|---|---|
| `@after_verify` | Cross-module checks with no compile-time dependency. Reruns when a runtime dependency changes. Must warn, not raise | [elixir/module.ex:544-560](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/module.ex#L544-L560) |
| `@external_resource` | Recompile the Elixir module when its `.tsx` changes, or when a missing file appears | [elixir/module.ex:256-278](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/module.ex#L256-L278) |
| `Mix.Task.Compiler` | Return diagnostics so editors show problems inline | [elixir/task.compiler.ex:21-26](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/mix/lib/mix/task.compiler.ex#L21-L26) |
| Mix listeners (1.18) | A process receives `{:modules_compiled, info}` with added, changed and removed modules, even from another OS process. The listener **must live in a dependency**, which Gizzard is | [elixir/task.compiler.ex:34-75](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/mix/lib/mix/task.compiler.ex#L34-L75) |
| Compilation tracers | See every remote call, import and struct expansion. Slow tracers slow every compile; `--tracer` is hard-deprecated in 1.21 for `:elixirc_options` | [elixir/code.ex:93-168](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/code.ex#L93-L168) |

Tracers are not needed here: `@after_verify` covers call-site checks at lower cost.

### 1.4 Other features worth using

| Feature | Since | Why it matters |
|---|---|---|
| `ExUnit.Case, parameterize: [...]` | 1.18 | Run one suite with SSR on/off, diffing on/off |
| `mix format` plugins by sigil or extension | existing | Format inline TSX ([elixir/format.ex:121-163](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/mix/lib/mix/tasks/format.ex#L121-L163)). 1.21 passes `:sigils` to plugins |
| `.formatter.exs` `:export` | existing | Ship `locals_without_parens` for the DSL ([elixir/format.ex:165-175](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/mix/lib/mix/tasks/format.ex#L165-L175)) |
| `mix format --migrate` | 1.18 | Only for Elixir's own deprecations. It is not a hook for library migrations; use Igniter upgrades (§6.1) |
| `mix help Mod.fun/arity`, `mix help app:pkg` | 1.19 | Agents can read docs from the shell |
| `mix source MODULE`, `mix test --dry-run` | 1.20 | Same |
| `@doc group:` shown in IEx autocomplete | 1.19 | Group props, events and test helpers |
| `Kernel.ParallelCompiler.pmap/2` | 1.19 | Parallel work inside macros. Plain `Task.async_stream` cannot load sibling modules since 1.19 |
| `@undefined_impl_description` | 1.18 | Put the fix in the protocol error, as `JSON.Encoder` does ([elixir/json.ex:38-59](https://github.com/elixir-lang/elixir/blob/4a28692668bef879029291b7ff329a84a1f933bb/lib/elixir/lib/json.ex#L38-L59)) |
| `Duration`, `to_timeout/1`, and `Duration` JSON encoding | before 1.20 | Accept durations in options |

Watch-outs: `require SomeModule` no longer expands to the module at compile time (1.20), and `String.to_atom/1` is soft-deprecated for `to_unsafe_atom/1` (1.21). Both come from the changelogs above.

---

## 2. LiveView 1.2 extension points

### 2.1 Declarative assigns: `attr` and `slot`

**How it works.** `use Phoenix.Component` registers module attributes plus `on_definition` and `before_compile` hooks ([phoenix_live_view/declarative.ex:251-259](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L251-L259)). It then generates a public `__components__/0` holding every attr and slot ([phoenix_live_view/declarative.ex:754-759](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L754-L759)). Call sites are recorded at template compile time ([phoenix_live_view/compiler.ex:892-931](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/tag_engine/compiler.ex#L892-L931)) and checked in `@after_verify` ([phoenix_live_view/declarative.ex:761-771](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L761-L771)).

**What it checks** ([phoenix_live_view/declarative.ex:1159-1217](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L1159-L1217)): missing required, wrong literal type, value outside `:values`, undefined attribute, and the slot equivalents.

**What it does not check.** Only literals have a type; anything else counts as `:any` ([phoenix_live_view/compiler.ex:939-960](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/tag_engine/compiler.ex#L939-L960), [phoenix_live_view/declarative.ex:1324-1333](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L1324-L1333)). A call with a spread root (`{@rest}`) skips the missing-required check.

**Supported types** are `:any`, `:boolean`, `:integer`, `:float`, `:string`, `:atom`, `:list`, `:map`, `:fun`, `:global`, `{:fun, n}` or a struct module ([phoenix_live_view/declarative.ex:417-474](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L417-L474)). There is no `{:list, X}` and no typed map. Unknown options raise ([phoenix_live_view/declarative.ex:556-562](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/declarative.ex#L556-L562)). **Richer types need Gizzard's own declaration, lowered to `attr`.**

**The key result [ran E1].** A macro can emit `attr`, `slot` and `def`, and call sites get every native warning:

```elixir
defsolid :counter do
  attr :count, :integer, required: true, doc: "current count"
  attr :size, :string, values: ["sm", "lg"], default: "sm"
end
```

```text
warning: attribute "count" in component Exp.UI.counter/1 must be an :integer, got: "1"
warning: missing required attribute "count" for component Exp.UI.counter/1
warning: attribute "size" in component Exp.UI.counter/1 must be one of ["sm", "lg"], got: "xl"
warning: undefined attribute "colour" for component Exp.UI.counter/1
```

**Trap found while running it.** LiveView replaces `def` with its own macro. A `def` quoted from a plain module resolves to `Kernel.def`, and compilation fails with "could not define attributes for function counter/1". The macro's own module must `use Phoenix.Component`, so that its quoted `def` resolves to LiveView's.

**State of the four libraries.** live_vue, live_react and live_solidjs declare no attrs on their render component. live_vue removed them because `:global` cannot accept arbitrary names ([live_vue#7](https://github.com/Valian/live_vue/issues/7)). live_svelte declares attrs only on its generic `<.svelte>` (`live_svelte/lib/live_svelte.ex:21-57`), so real props sit unchecked in one `:map`.

### 2.2 Change tracking: how a component learns what changed

- `assigns.__changed__` is `nil` on first render, otherwise a map of changed keys. The public check is `changed?/2` ([phoenix_live_view/phoenix_component.ex:1547-1558](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component.ex#L1547-L1558)).
- When an assign is a list, map or tuple, LiveView stores the **old value** in `__changed__`; otherwise it stores `true` ([phoenix_live_view/utils.ex:98-112](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/utils.ex#L98-L112)).
- For a child component, each attribute's entry comes from the assigns its expression reads ([phoenix_live_view/engine.ex:803-845](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/engine.ex#L803-L845), [phoenix_live_view/engine.ex:880-923](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/engine.ex#L880-L923)).

**The trap that already bit live_vue.** For `summary={summary(@parent)}`, the entry for `summary` is the old value of `@parent`, not the old `summary`. live_vue diffs against it (`live_vue/lib/live_vue.ex:192-219`) and sends wrong patches or crashes. This is [live_vue#160](https://github.com/Valian/live_vue/issues/160), open, with a published repro. I confirmed the mechanism in both sources but did not run it myself.

**Rule for Gizzard:** use `__changed__` only as a yes/no signal. For patches, diff against the last *encoded* props that were actually sent.

**Spreads disable tracking.** `<.x {assigns} />` with a dynamic root sets `__changed__: nil` ([phoenix_live_view/engine.ex:841-845](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/engine.ex#L841-L845)). live_svelte's generated shortcuts call the inner component with `{@__slot_assigns}` (`live_svelte/lib/components.ex:47-54`), so they hit this path. Generated wrappers should call the renderer with the assigns map directly, as live_vue does (`live_vue/lib/live_vue/components.ex:53-60`).

**`assign/3` inside a component** updates `__changed__` correctly, including for defaults ([phoenix_live_view/phoenix_component.ex:1425-1437](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component.ex#L1425-L1437)). The existing libraries edit `__changed__` by hand (`live_vue/lib/live_vue.ex:154-158`, `live_solidjs/lib/live_solidjs.ex:74`).

### 2.3 Function components or LiveComponents

| | Function component | LiveComponent |
|---|---|---|
| State on the server | None | Own assigns, survives renders |
| Remembers last sent props | No | Yes |
| Own `handle_event` | No | Yes, via `phx-target` |
| Lifecycle hooks | n/a | `attach_hook` raises on stateful components ([phoenix_live_view/lifecycle.ex:99](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/lifecycle.ex#L99)) |
| Change tracking | By attribute | Skipped at the call site; it has its own ([phoenix_live_view/engine.ex:805-807](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/engine.ex#L805-L807)) |

A public function component keeps the native feel. Remembering the last encoded props needs state somewhere. The options are an internal LiveComponent per island, or the process dictionary, which live_svelte uses (`live_svelte/lib/live_svelte.ex:80-88`). The LiveComponent has a real lifecycle, so its memory is released when the island goes away. **[Design choice, not verified by prototype.]**

Phoenix's own rules tell agents to avoid LiveComponents without a strong reason ([phoenix/liveview.md:4](https://github.com/phoenixframework/phoenix/blob/5cf7b8ec0c136204e287a5df77ca2878f9a8556b/usage-rules/liveview.md?plain=1#L4)). Keep this one internal.

### 2.4 `on_mount` and `attach_hook`

Stages are `:handle_async`, `:handle_event`, `:handle_info`, `:handle_params` and `:after_render` ([phoenix_live_view/lifecycle.ex:49-75](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/lifecycle.ex#L49-L75)). An event hook may return `{:cont, socket}`, `{:halt, socket}` or `{:halt, reply, socket}` ([phoenix_live_view/lifecycle.ex:181-194](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/lifecycle.ex#L181-L194)).

That is enough to validate and cast declared client events before the user's `handle_event/3` runs, and to reply with structured errors. **Limit:** the hook sits on the LiveView. Events targeted at a LiveComponent need a different route.

### 2.5 Events and JS commands

| API | Fact for Gizzard | Source |
|---|---|---|
| `push_event/3` | Reaches **all** hooks handling that name. Scoping is the caller's job, by namespacing | [phoenix_live_view/phoenix_live_view.ex:818-834](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view.ex#L818-L834) |
| `%JS{}` | Encodes to JSON since 1.2, so commands can be props or event payloads | [phoenix_live_view/js.ex:232-253](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/js.ex#L232-L253) |
| Hook `pushEvent` | Promise-returning form, but payload is `unknown` and the reply is `any` | [phoenix_live_view/view_hook.ts:98-111](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/assets/js/phoenix_live_view/view_hook.ts#L98-L111) |
| `phx:before-navigate` | Cancel navigation, for unsaved form state (1.2.8) | [changelog](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/CHANGELOG.md) |

The untyped `unknown` / `any` pair is exactly the gap that generated event types would fill.

### 2.6 Streams and async

- `%LiveStream{}` is `@moduledoc false`. It holds `inserts`, `deletes`, `reset?` ([phoenix_live_view/live_stream.ex:1-12](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/live_stream.ex#L1-L12)). Enumerating it outside a HEEx comprehension raises ([phoenix_live_view/live_stream.ex:101-116](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/live_stream.ex#L101-L116)).
- All four libraries read those private fields. The insert tuple already has five elements ([phoenix_live_view/live_stream.ex:69-73](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/live_stream.ex#L69-L73)), so isolate this in one adapter module with its own test.
- `stream_async/4` assigns an `AsyncResult` **and** a stream under the same name ([phoenix_live_view/phoenix_live_view.ex:2432-2446](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view.ex#L2432-L2446)). Its `reset:` option resets the loading state, not the stream.
- `%AsyncResult{}` has `ok?`, `loading`, `failed`, `result` ([phoenix_live_view/async_result.ex:7-18](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/async_result.ex#L7-L18)). It maps well to a TypeScript union and to Solid's resource states. `failed` may contain raw exit reasons: live_vue, live_react and live_solidjs pass them to the browser (`live_vue/lib/live_vue/encoder.ex:428-445`). Send a generic failure unless the developer opts in.

### 2.7 Colocated code and macro components

- `Phoenix.Component.MacroComponent` is `@moduledoc false` ([phoenix_live_view/macro_component.ex:1-2](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/macro_component.ex#L1-L2)). The team says it plans to make it public ([1.1 changelog](https://github.com/phoenixframework/phoenix_live_view/blob/v1.1.36/CHANGELOG.md)).
- A third-party module works today **[ran E4]**: `<script :type={Gz.Solid} name="Counter" lang="tsx">` was removed from the output, and its data appeared in `__phoenix_macro_components__/0`.
- Limits: no interpolation, no nested components, and attributes must be static ([phoenix_live_view/macro_component.ex:241-280](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component/macro_component.ex#L241-L280)).
- Manifests are written only for a hard-coded pair, `ColocatedJS` and `ColocatedCSS` ([phoenix_live_view/colocated_assets.ex:208-214](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/colocated_assets.ex#L208-L214)).

**A public route exists.** Documented `ColocatedJS` options are `name`, `key`, `extension` and `manifest` ([phoenix_live_view/colocated_js.ex:157-176](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/colocated_js.ex#L157-L176)). So inline Solid needs no private API:

```heex
<script :type={Phoenix.LiveView.ColocatedJS}
        name="Counter" key="components" extension="tsx" manifest="solid.ts">
  export default (props) => <button>{props.count}</button>
</script>
```

LiveView writes the file and an importable manifest under `_build/$MIX_ENV/phoenix-colocated/my_app`. This also avoids the approach in live_vue, whose sigil writes into `assets/` during macro expansion (`live_vue/lib/live_vue.ex:389-394`). `UNVERIFIED`: that vite-plugin-solid compiles `.tsx` files located in `_build`.

---

## 3. Compile-time DX patterns

| Library | Mechanism | What the developer sees | Fit for Gizzard |
|---|---|---|---|
| **Verified routes** | Each `~p` accumulates in an attribute; `@after_verify` checks the router and calls `IO.warn` ([phoenix/verified_routes.ex:309-335](https://github.com/phoenixframework/phoenix/blob/5cf7b8ec0c136204e287a5df77ca2878f9a8556b/lib/phoenix/verified_routes.ex#L309-L335)) | Warning at the call site, no compile dependency on the router | Template for "this event name is not declared" |
| **Component attrs** | Recorded calls + `__components__/0` + `@after_verify` (§2.1) | Warnings, and generated docs for each component | Reuse directly |
| **Ecto schemas** | `__schema__/1` reflection ([ecto/schema.ex:450-475](https://github.com/elixir-ecto/ecto/blob/3476e19df6bef78c47f9919a3d26ccae65513767/lib/ecto/schema.ex#L450-L475)), `__after_verify__/1` for associations ([ecto/schema.ex:2318-2324](https://github.com/elixir-ecto/ecto/blob/3476e19df6bef78c47f9919a3d26ccae65513767/lib/ecto/schema.ex#L2318-L2324)) | Reflection other tools build on | `__gizzard__/1` as public reflection |
| **Gettext** | Macros register messages in an agent during a dedicated extraction compile ([gettext/extractor.ex:39-99](https://github.com/elixir-gettext/gettext/blob/1b0d9e91fe55837b1eb31f1a364bf42ab323876b/lib/gettext/extractor.ex#L39-L99)) | `mix gettext.extract` | Avoid: needs a forced recompile. Reflection is simpler |
| **NimbleOptions** | One schema gives validation, docs and a typespec ([nimble_options/nimble_options.ex:349-364](https://github.com/dashbitco/nimble_options/blob/7e3f8737e80cc7c76c36c3e9932c63dbce2e8229/lib/nimble_options.ex#L349-L364), [nimble_options/nimble_options.ex:424-486](https://github.com/dashbitco/nimble_options/blob/7e3f8737e80cc7c76c36c3e9932c63dbce2e8229/lib/nimble_options.ex#L424-L486)) | Good errors, docs that never drift | Use for config and macro options |
| **Spark** | Transformers and verifiers; verifiers add no compile dependencies ([spark/verifier.ex:6-13](https://github.com/ash-project/spark/blob/bbc136295f43b6d8ccfe538d2a55c32cd824d933/lib/spark/dsl/verifier.ex#L6-L13)) | Rich DSL errors, generated cheat sheets, `Spark.Test.dsl_errors` | Too heavy for a core dependency |

**Two details to copy.** Phoenix and LiveView store file paths relative to the project and expand them when warning, because Mix stores diagnostics by absolute path ([phoenix/verified_routes.ex:1004-1011](https://github.com/phoenixframework/phoenix/blob/5cf7b8ec0c136204e287a5df77ca2878f9a8556b/lib/phoenix/verified_routes.ex#L1004-L1011)). LiveView does the same ([phoenix_live_view/compiler.ex:913-916](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/tag_engine/compiler.ex#L913-L916)). Without it, warnings from git worktrees or copied builds point to the wrong tree.

**Editor completion.** Spark's completion is a plugin for ElixirSense, and its own guide says it works only with ElixirLS ([spark/setup-autocomplete.md:9-13](https://github.com/ash-project/spark/blob/bbc136295f43b6d8ccfe538d2a55c32cd824d933/documentation/how_to/setup-autocomplete.md?plain=1#L9-L13)). Plain functions and `attr` metadata need no plugin. That favours generating real functions over a custom DSL.

### Recommended shape

```elixir
defmodule MyAppWeb.Solid do
  use Gizzard.Components          # does `use Phoenix.Component` inside

  solid :cart, from: "Cart.tsx" do
    prop :items, {:list, MyApp.Item}, required: true
    prop :currency, :string, values: ~w(EUR USD), default: "EUR"
    event :remove, %{id: :integer}             # client -> server
    push  :flash_item, %{id: :integer}         # server -> client
    slot  :empty
  end
end
```

| Declaration | Generated | Checked by |
|---|---|---|
| `prop` | `attr` with the nearest native type, plus the full type in `__gizzard__/1` | LiveView for literals; a dev and test runtime check for the rest |
| `event` | Cast and validation in an `:handle_event` hook, a TypeScript callback type | Runtime on the server, `tsc` on the client |
| `push` | `push_cart_flash_item(socket, %{id: id}) when is_integer(id)` | The Elixir type checker (E2) |
| `from:` | `@external_resource` plus an existence check | Compile-time warning naming the path tried |

**TypeScript output.** Read `__gizzard__/1` from compiled modules after `:elixir` finishes. `Mix.Task.Compiler.after_compiler(:elixir, ...)` is how LiveView writes its manifests ([phoenix_live_view/phoenix_live_view.ex:18-33](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/mix/tasks/compile/phoenix_live_view.ex#L18-L33)). Write only files whose content changed, so Vite does not reload needlessly.

---

## 4. TypeScript generation from Elixir

### 4.1 `ash_typescript` 0.20

| Topic | What it does | Source |
|---|---|---|
| Output | RPC functions, shared types, Zod or Valibot schemas, route helpers, typed channel helpers, Markdown and JSON manifests | [ash_typescript/ash_typescript.codegen.ex:6-9](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/mix/tasks/ash_typescript.codegen.ex#L6-L9) |
| Drift check | `--check` fails when generated files are stale; `--dry-run` prints changes | [ash_typescript/ash_typescript.codegen.ex:22-40](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/mix/tasks/ash_typescript.codegen.ex#L22-L40) |
| Typed actions | `rpc_action` in the domain. Each returns a `success` union | [ash_typescript/error-handling.md:14-32](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/error-handling.md?plain=1#L14-L32) |
| Field selection | The client lists fields and TypeScript infers the result. There is deliberately no "select all" | [ash_typescript/field-selection.md:19-38](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/field-selection.md?plain=1#L19-L38) |
| Relationships, embeds | Nested selection; relationships also take `page`, `filter`, `sort` where the action allows | [ash_typescript/field-selection.md:105-144](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/field-selection.md?plain=1#L105-L144) |
| Aggregates | `count` and `sum` are `number`; `min`, `max`, `first` fall back to `any` at kind level | [ash_typescript/type_mapper.ex:80-91](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/ash_typescript/codegen/type_mapper.ex#L80-L91) |
| Decimals, dates | Named aliases (`Decimal`, `UtcDateTime`), not bare `string` | [ash_typescript/type_mapper.ex:31-51](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/ash_typescript/codegen/type_mapper.ex#L31-L51) |
| Typed queries | A server-side field list gives plain maps, a result type and a fields constant. Built for page props | [ash_typescript/typed-queries.md:51-79](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/typed-queries.md?plain=1#L51-L79) |
| Transport | HTTP, or Phoenix channels with `generate_phx_channel_rpc_actions` | [ash_typescript/phoenix-channels.md:12-24](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/features/phoenix-channels.md?plain=1#L12-L24) |
| Typed channels | Payload types from PubSub publications with a `returns` type | [ash_typescript/typed-channels.md:29-75](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/typed-channels.md?plain=1#L29-L75) |
| Errors | `type`, `message`, `shortMessage`, `vars`, `fields`, `path`, `details`, `errorId`. Unknown errors are withheld and logged by ID | [ash_typescript/error-handling.md:34-88](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/error-handling.md?plain=1#L34-L88) |

**Runtime moved.** The server pipeline now lives in `ash_rpc` and 0.20 no longer depends on ash_phoenix ([changelog](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/CHANGELOG.md)).

**What Gizzard can reuse:**

- **`Ash.Info.Manifest`** is documented and lives in Ash core. It gives resolved types, nullability, enum values, union members and public fields ([ash/manifest.ex:5-45](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/info/manifest.ex#L5-L45), [ash/type.ex:24-102](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/info/manifest/type.ex#L24-L102)). This is the right source for Ash prop types.
- **Not the type mapper.** `AshTypescript.Codegen.TypeMapper` is `@moduledoc false` ([ash_typescript/type_mapper.ex:6](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/ash_typescript/codegen/type_mapper.ex#L6)).
- **Its generated types.** If the app has `ash_types.ts`, a Gizzard prop type can import from it instead of emitting a second copy.
- **Its error shape**, so one client error component serves both RPC and LiveView forms.
- **Its installer already accepts `--framework solid`** ([ash_typescript/ash_typescript.install.ex:18](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/lib/mix/tasks/ash_typescript.install.ex#L18)).

### 4.2 Other generators

I found no package named `elixir_ts` on Hex (the API returned 404). These exist:

| Package | Source of types | Worth copying |
|---|---|---|
| [typelizer 0.2.0](https://hex.pm/packages/typelizer) | Serializer DSL, Ecto schemas, Inertia page props | One normalized type form feeds **both** the runtime encoder and the TypeScript writer (`lib/typelizer/type_spec.ex:1-18`). Dev and test plug validates rendered props. `mix typelizer.check` for CI |
| [elixir_ts_rpc 0.0.2](https://hex.pm/packages/elixir_ts_rpc) | `@spec` read from BEAM debug info | Clever, but typespecs are due to leave the language (§1.1) |
| [typeri 0.1.1](https://hex.pm/packages/typeri) | Peri schemas | Small |
| [alva 0.1.1](https://hex.pm/packages/alva) | Ash resources, for LiveVue | Closest prior art, see below |

**`alva` is "Ash + LiveView + Vue, typed"**, and its limits are instructive:

- Its serializer keeps public fields and omits `NotLoaded` and `ForbiddenField` (`lib/alva/serializer.ex:133-144`). Good.
- Any other struct goes through `Map.from_struct/1` (`lib/alva/serializer.ex:79-88`). An `%Ash.Page.Offset{}` takes that path, and its `rerun` field holds the query and the actor (§5.3). **An allow-list must be the default for unknown structs.**
- Its type mapper sends decimals as `number` and unknown types as `any` (`lib/alva/codegen/type_mapper.ex:8-17`). Ash encodes decimals as strings in `ash_rpc` ([ash_rpc/result_processor.ex:537-538](https://github.com/ash-project/ash_rpc/blob/ba8d8745df3a5ef21a3ee96e3a8162b9f2824379/lib/ash_rpc/result_processor.ex#L537-L538)).

**live_vue** has no generated prop types. Developers write `defineProps` by hand, and nothing links it to the call site. A search of all four repositories found no codegen of `.d.ts` files.

---

## 5. Ash integration surface

### 5.1 `AshPhoenix.Form`

**Structure.** A struct with `source` (changeset, query or action input), `data`, `params`, nested `forms`, `form_keys`, `touched_forms`, `opts` and error state ([ash_phoenix/form.ex:161-192](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L161-L192)). `to_form/1` wraps it in `%Phoenix.HTML.Form{}` with `source: form`, `data: record`, and `hidden` fields ([ash_phoenix/form.ex:6335-6370](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L6335-L6370)).

| Need | Public API | Source |
|---|---|---|
| Current value | `AshPhoenix.Form.value/2`; turns `NotLoaded` into `nil` | [ash_phoenix/form.ex:3342-3363](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L3342-L3363) |
| All errors | `errors(form, for_path: :all)` gives `%{path => errors}`; `format:` is `:raw`, `:simple` or `:plaintext` | [ash_phoenix/form.ex:2994-3000](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L2994-L3000), [ash_phoenix/form.ex:3122-3169](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L3122-L3169) |
| Hidden fields | `hidden_fields/1`: primary key, `_form_type`, `_touched`, `_union_type`, `_index` | [ash_phoenix/form.ex:4025-4064](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L4025-L4064) |
| Input hints | `input_validations/3`: `required`, `min`, `max`, `step` | [ash_phoenix/form.ex:6409-6472](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L6409-L6472) |
| Validate | `validate(form, params, target: ...)` marks touched fields | [ash_phoenix/form.ex:1307-1362](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L1307-L1362) |
| Submit | `submit(form, params: params)` returns `{:ok, result}` or `{:error, form}` | [ash_phoenix/form.ex:2172-2260](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L2172-L2260) |
| Nested | `add_form/3`, `remove_form/3`, `sort_forms/3`, or `_add_*`, `_drop_*`, `_sort_*` params | [ash_phoenix/nested-forms.md:105-349](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/documentation/topics/nested-forms.md?plain=1#L105-L349) |

**Error text.** Errors become form errors through the `AshPhoenix.FormData.Error` protocol as `{field, message, vars}` ([ash_phoenix/error.ex:5-17](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form_data/error.ex#L5-L17)). Errors with no implementation do not appear on the form; Ash logs a warning instead ([ash_phoenix/helpers.ex:119-123](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form_data/helpers.ex#L119-L123)). Ash already ships an adapter for another SPA bridge, `AshPhoenix.Inertia.Error`, which flattens paths to `"customer.contact.email"` ([ash_phoenix/error.ex:87-118](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/inertia/error.ex#L87-L118)). That is a precedent for `AshPhoenix`-side support.

**What breaks in the existing encoder [ran E7].** live_vue handles non-Ecto forms by merging `form.data` into the values (`live_vue/lib/live_vue/encoder.ex:248-259`). For an Ash form, `form.data` is the record itself, so:

1. It raises `protocol LiveVue.Encoder not implemented for T.Post`.
2. If the developer follows the message and derives encoders, a forbidden field reaches the browser as `%{type: :attribute, field: :salary, original_value: nil}`. That is a truthy object in place of a value.
3. By reading the code, errors come from the top-level `form.errors` only (`encoder.ex:301-303`), so nested errors are lost.

The other three have the same fallback (`live_solidjs/lib/live_solidjs/encoder.ex:253-255`, `live_react/lib/live_react/encoder.ex:329-331`, `live_svelte/lib/live_svelte/encoder.ex:178-180`). I ran only live_vue's.

**How a client form hook can drive it:**

```text
client                                 server
------                                 ------
createForm(props.form)
  edit "items[0].qty"  -- validate -->  AshPhoenix.Form.validate(form, params,
                                          target: ["order","items","0","qty"])
                       <-- form prop --  encoded form (values, errors, paths)
  add("items")         -- add -------->  AshPhoenix.Form.add_form(form, "order[items]")
  submit()             -- submit ----->  AshPhoenix.Form.submit(form, params: params)
```

Requirements: send **string-keyed** params; include `hidden` values, or updates of nested records will not match by primary key ([ash_phoenix/form.ex:1384-1412](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/form/form.ex#L1384-L1412)); send `_target`; send `_unused_` keys so `used_input?/1` keeps working ([phoenix_live_view/phoenix_component.ex:1758](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_component.ex#L1758)). live_vue's hook sends only `{form_name: data}` (`live_vue/assets/useLiveForm.ts:288`).

### 5.2 `AshPhoenix.LiveView` and PubSub

- `keep_live(socket, :posts, callback, subscribe: ..., results: :keep | :lose, refetch_window: ...)` stores a query and reruns it on notification ([ash_phoenix/live_view.ex:17-61](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/live_view.ex#L17-L61)). With `load_until_connected?`, the assign is the atom `:loading` ([ash_phoenix/live_view.ex:148-150](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/live_view.ex#L148-L150)), so a list prop may briefly be an atom.
- Results are ordinary assigns. `keep_live` therefore works with Gizzard if encoding and diffing work. Lists need `id` as the diff key.
- `assign_page_and_stream_result/3` splits a page into a stream plus a page whose results are `nil` ([ash_phoenix/live_view.ex:787-794](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/live_view.ex#L787-L794)). The client needs both props.
- `Ash.Notifier.PubSub` sends a `%Notification{}` holding `data`, `changeset` and `actor` ([ash/notification.ex:22](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/notifier/notification.ex#L22)).

**Authorisation gap.** `notification.data` comes from the action run by the *writer*. Nothing in the notifier re-authorises it for each subscriber ([ash/pub_sub.ex:262-276](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/notifier/pub_sub/pub_sub.ex#L262-L276)). This is my reading of the source, not a statement in Ash's docs. **Never forward a notification's record to the browser.** Use it as a signal and refetch with the current actor, which is what `handle_live/3` does. For typed payloads, use a publication with `transform` and `returns`.

### 5.3 Serialising Ash data safely

| Value | What it carries | Must do | Evidence |
|---|---|---|---|
| Record | **Private attributes too**: a normal `Ash.read!` returned `internal: "note"` | Encode `public_fields/1` only | [ran E6], [ash/info.ex:1030-1041](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/resource/info.ex#L1030-L1041) |
| Private fields | Shown by default even with field policies | Same | [ash/policies.md:860-880](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/documentation/topics/security/policies.md?plain=1#L860-L880) |
| `%Ash.NotLoaded{}` | Relationship, calculation, aggregate or unselected attribute | Omit the key; never send `null` for "not loaded" | [ash/not_loaded.ex:5-13](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/not_loaded.ex#L5-L13) |
| `%Ash.ForbiddenField{}` | `original_value` **holds the real value for embedded attributes**; `inspect` hides it | Never `Map.from_struct/1` it | [ash/forbidden_field.ex:13-17](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/forbidden_field.ex#L13-L17), [ash/helpers.ex:1178-1187](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/actions/helpers.ex#L1178-L1187) |
| `%Ash.Page.Offset{}` / `Keyset{}` | `rerun` contains the query and options, **including the actor** | Build the page map by hand | [ran E6: actor `%{token: "SECRET"}` was in `page.rerun`], [ash/offset.ex:13-23](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/page/offset.ex#L13-L23) |
| `%Ash.CiString{}`, `%Ash.Union{}` | Wrapped values | Unwrap; tag unions | [ash_rpc/result_processor.ex:540-546](https://github.com/ash-project/ash_rpc/blob/ba8d8745df3a5ef21a3ee96e3a8162b9f2824379/lib/ash_rpc/result_processor.ex#L540-L546) |
| `aggregates`, `calculations`, `__metadata__`, `__meta__` | Internal maps on every record | Drop | [ash/schema.ex:66-70](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/resource/schema.ex#L66-L70) |

**Why deriving is the wrong tool.** `@derive {JSON.Encoder, only: [...]}` on a resource has three faults. The list is static, while loaded state varies per query. `NotLoaded` and `ForbiddenField` define no JSON encoder in Ash, so an unloaded field raises. Deriving encoders for those two structs to silence the error exposes `original_value`.

**Ash's own answer** is in `ash_rpc`: forbidden becomes `nil`, unloaded is skipped ([ash_rpc/result_processor.ex:144-150](https://github.com/ash-project/ash_rpc/blob/ba8d8745df3a5ef21a3ee96e3a8162b9f2824379/lib/ash_rpc/result_processor.ex#L144-L150), [ash_rpc/result_processor.ex:284-296](https://github.com/ash-project/ash_rpc/blob/ba8d8745df3a5ef21a3ee96e3a8162b9f2824379/lib/ash_rpc/result_processor.ex#L284-L296)). Its comment names the leak through `original_value` explicitly ([ash_rpc/result_processor.ex:514-518](https://github.com/ash-project/ash_rpc/blob/ba8d8745df3a5ef21a3ee96e3a8162b9f2824379/lib/ash_rpc/result_processor.ex#L514-L518)).

**One improvement on `nil`.** `null` cannot be told apart from an empty value. Gizzard could omit the key and list forbidden names separately, or offer that as an option. The generated type must then mark every policy-protected field optional. `Ash.can_see_fields/4` answers visibility up front, without records ([ash/policies.md:835-845](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/documentation/topics/security/policies.md?plain=1#L835-L845)).

### 5.4 Pagination to the client

```elixir
%{results: [...], hasMore: page.more?, count: page.count,
  limit: page.limit, offset: page.offset}                 # Offset
%{results: [...], hasMore: page.more?, count: page.count,
  limit: page.limit, before: page.before, after: page.after} # Keyset
```

- Match `ash_typescript`, whose client pages expose `results`, `hasMore` and `count` ([ash_typescript/field-selection.md:122-133](https://github.com/ash-project/ash_typescript/blob/d255a4b222b6fdef0b1eb9e46fa7a62d8c411a4a/documentation/guides/field-selection.md?plain=1#L122-L133)).
- `before` and `after` are the cursors the page was *requested* with ([ash/keyset.ex:106-107](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/page/keyset.ex#L106-L107)). For next and previous links, use `AshPhoenix.LiveView.page_link_params/2`, which reads the first and last record ([ash_phoenix/live_view.ex:426-498](https://github.com/ash-project/ash_phoenix/blob/105a201a1492ba6a0389330a76905fc1bc512151/lib/ash_phoenix/live_view.ex#L426-L498)).
- Keyset cursors expose sort values. They are signed only when `:keyset_signing_secret` is set; otherwise they are plain JSON ([ash/keyset.ex:12-23](https://github.com/ash-project/ash/blob/008c6b54016dee2b53c8736d5ccf07d72a1d39ea/lib/ash/page/keyset.ex#L12-L23)).

### 5.5 `ash_typescript` beside LiveView

They do not conflict: different transports, and separate generated files. Suggested split:

- **LiveView props** for page state, live updates and anything the server owns.
- **RPC** for client-driven reads such as search boxes and infinite lists.
- **One type source.** Reuse `ash_types.ts` when present (§4.1).
- **Two auth paths.** RPC reads the actor from the `conn` or channel, LiveView from the socket. Say so in the docs.

### 5.6 What "just works" requires

Passing an Ash record, page or `AshPhoenix.Form` as a prop is safe only if Gizzard does all of this:

1. **Detect resources** with `Ash.Resource.Info.resource?/1`, behind `Code.ensure_loaded?(Ash)`. Ash stays an optional dependency.
2. **Allow-list fields** from `public_fields/1`, with an optional narrower `fields:` list per prop.
3. **Omit `NotLoaded`. Redact `ForbiddenField` before anything else can touch it.** Never read `original_value`.
4. **Recurse** through relationships, embeds, unions, arrays and calculations with the same rules.
5. **Build pages by hand.** Never encode `rerun`.
6. **Encode forms through the public API**: `value/2`, `errors(for_path: :all)`, `hidden_fields/1`, `input_validations/3`, over the nested `forms`. Never encode `form.data`, `form.source` or `form.opts`; `opts` can hold the actor.
7. **Refuse unknown structs** with an error that shows the fix. Do not fall back to `Map.from_struct/1`.
8. **Apply the same encoder everywhere**: first render, diffs, streams, event replies, `push_event` payloads and SSR input. A safe prop path with a raw `push_event` path is not safe.
9. **Diff encoded values, not structs**, so patches cannot carry a field the encoder removed.
10. **Never load data.** Encoding must not call `Ash.load`; that would hide queries and choose an actor implicitly.
11. **Warn in dev** when a declared prop field arrives as `NotLoaded`, naming the `load:` to add.
12. **Document the boundary.** Field policies run only when the read is authorised. With `authorize?: false`, Gizzard cannot know what to hide.

---

## 6. Installers and agent-friendliness

### 6.1 Igniter

| Capability | Detail | Source |
|---|---|---|
| Auto-run | `mix igniter.install gizzard` runs `mix gizzard.install` if it exists | [igniter/writing-generators.md:63-65](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/documentation/writing-generators.md?plain=1#L63-L65) |
| Patch, not paste | Config, deps, formatter, application and module helpers; shows a diff first (line 53 of the same guide) | [igniter/writing-generators.md:107-114](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/documentation/writing-generators.md?plain=1#L107-L114) |
| Compose | `compose_task/4` calls other installers | [igniter/igniter.ex:492-537](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/lib/igniter.ex#L492-L537) |
| Unattended | `--yes`, `--dry-run`, `--only`, `--skip-installed` | [igniter/igniter.install.ex:33-45](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/lib/mix/tasks/igniter.install.ex#L33-L45) |
| Tell the user | `add_notice`, `add_warning`, `add_issue` | [igniter/igniter.ex:411-423](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/lib/igniter.ex#L411-L423) |
| Test installers | `phx_test_project/1`, `assert_has_patch/3`, `assert_creates/3`, `assert_unchanged/1` | [igniter/test.ex:59-649](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/lib/igniter/test.ex#L59-L649) |
| Upgrades | `mix igniter.upgrade` runs a package's own `gizzard.upgrade` task with the old and new versions | [igniter/upgrades.md:10-24](https://github.com/ash-project/igniter/blob/14cc2573181abaf3423475b9d6d3e96e62f2539a/documentation/upgrades.md?plain=1#L10-L24) |

**JavaScript is the weak spot.** Igniter's code helpers target Elixir. live_vue edits `app.js` and the Vite config with `update_file` and string work (`live_vue/lib/mix/tasks/live_vue.install.ex:106-147`). `igniter_js` 0.5.3 offers JavaScript codemods through a NIF. The safer option is to change as little JavaScript as possible: generate one Gizzard-owned file and add one import.

### 6.2 `usage_rules`

- A package ships `usage-rules.md`, optional sub-rules in `usage-rules/`, and optional ready-made skills in `usage-rules/skills/<name>/SKILL.md`. All must be listed in the Hex package's `files` ([usage_rules/README.md:381-429](https://github.com/ash-project/usage_rules/blob/917123b6129d331f029dbbc499c3644a39cfb847/README.md?plain=1#L381-L429)).
- Projects sync with `mix usage_rules.sync`, driven by `mix.exs`, into `AGENTS.md`, `CLAUDE.md` or skills ([usage_rules/README.md:43-95](https://github.com/ash-project/usage_rules/blob/917123b6129d331f029dbbc499c3644a39cfb847/README.md?plain=1#L43-L95)).
- `mix usage_rules.validate` finds references to functions that do not exist ([usage_rules/README.md:431-442](https://github.com/ash-project/usage_rules/blob/917123b6129d331f029dbbc499c3644a39cfb847/README.md?plain=1#L431-L442)). Run it in CI.
- Phoenix ships rules in the package and writes them into new projects' `AGENTS.md` between markers ([phoenix/generator.ex:131-165](https://github.com/phoenixframework/phoenix/blob/5cf7b8ec0c136204e287a5df77ca2878f9a8556b/installer/lib/phx_new/generator.ex#L131-L165)).

### 6.3 Docs that agents can read

- ex_doc generates HTML, **Markdown** and `llms.txt` by default ([ex_doc/docs.ex:15-17](https://github.com/elixir-lang/ex_doc/blob/cf6fea993f026684113ce048720bab1fdd21db94/lib/mix/tasks/docs.ex#L15-L17)). Every page has a `.md` twin: [Phoenix.Component.md](https://phoenix-live-view.hexdocs.pm/Phoenix.Component.md) returned 200 as `text/markdown`.
- So `llms.txt` is not a feature to build. The work is good descriptions, grouped functions and doctests.
- Tidewave gives agents `project_eval`, `get_docs`, `get_logs` and `get_source_location` in the running app ([tidewave_phoenix/README.md:99-123](https://github.com/tidewave-ai/tidewave_phoenix/blob/bf1f223f4897ada38ecc7e72c3f61bdcced4e46a/README.md?plain=1#L99-L123)). Anything Gizzard exposes as a plain function is reachable by `project_eval` with no integration work.

### 6.4 Survey

| | Installer | Usage rules | Errors that state the fix |
|---|---|---|---|
| **Ash** | Yes | Main file plus 16 sub-rules | Yes. A missing setting printed the exact `config` line, the trade-off and a docs link [seen in E6] |
| **Igniter** | It is one | Main file | Issues, warnings, notices |
| **Phoenix** | `phx.new` | 5 files plus templates | Yes, for example the `attr` type list |
| **live_vue** | Yes | Main file, pasted into `AGENTS.md` by the installer (`live_vue.install.ex:750-770`) | Yes, encoder errors |
| **live_svelte** | Yes | None | Partly |
| **live_react, live_solidjs** | A copy-files task only | None | Encoder errors |

### 6.5 Checklist: "agent-friendly" for Gizzard

**Set up**
- [ ] `mix igniter.install gizzard --yes` works on a fresh `phx.new` app with no prompts, and a second run changes nothing.
- [ ] `mix gizzard.doctor` checks the bundler, hook registration, SSR and stale types. It exits non-zero and prints one fix per problem.

**Feedback**
- [ ] A wrong prop, unknown event or missing component file is a **compile warning** with file and line.
- [ ] Every raise says what was received, what was expected, and code to paste.
- [ ] `mix gizzard.gen.types --check` fails CI on drift.
- [ ] `mix compile --warnings-as-errors && mix test && tsc --noEmit` catches any contract mistake without a browser.

**Knowledge**
- [ ] `usage-rules.md` under about 150 lines, with sub-rules for `forms`, `streams`, `ash`, `ssr` and `testing`, and one shipped skill.
- [ ] `mix usage_rules.validate` in CI.
- [ ] Rules cover Solid's own traps for agents trained on React: do not destructure props, use `<For>` and `<Show>`.
- [ ] Runnable doctests on every pure function, and `@doc group:` on public functions.

**Introspection**
- [ ] `Gizzard.Info.components/1` lists components, props, events and source files as plain data.
- [ ] `mix gizzard.components --format json` prints the same.
- [ ] One obvious way to do each thing. No parallel syntaxes such as live_vue's `~V` and `~VUE`.

---

## 7. Testing

### 7.1 What each tool can do

| Tool | Runs JS | Good for | Limit |
|---|---|---|---|
| `Phoenix.LiveViewTest` | No | Props, events, replies, pushes | A Solid island is an element with data attributes |
| `phoenix_test` 0.14 | No, stated in its README ([phoenix_test/README.md:30-32](https://github.com/germsvel/phoenix_test/blob/97ea76b7500b2ff55997649bb56c089dd15d54c9/README.md?plain=1#L30-L32)) | User-style flows on LiveView-rendered parts | Cannot see Solid content. Its driver protocol is `@moduledoc false` ([phoenix_test/driver.ex:1-2](https://github.com/germsvel/phoenix_test/blob/97ea76b7500b2ff55997649bb56c089dd15d54c9/lib/phoenix_test/driver.ex#L1-L2)) |
| `phoenix_test_playwright` 0.19 | Yes | The same API in a real browser, with traces and `async: true` | Needs Node, a browser and a built bundle ([phoenix_test_playwright/README.md:44-60](https://github.com/ftes/phoenix_test_playwright/blob/c2a28f1591124b9627444f0a7c75635d0a6085f2/README.md?plain=1#L44-L60)) |
| `playwright_ex` 1.66 | Yes | Direct Playwright port; Mix installs the driver | Lower level. It recommends `fluffy` for Phoenix tests ([playwright_ex/README.md:7-22](https://github.com/ftes/playwright_ex/blob/77f59dd1e8f7b151d4db539fdfd98b5adf42d074/README.md?plain=1#L7-L22)) |
| [`fluffy`](https://hex.pm/packages/fluffy) 0.9.1 | Optional | One API, in-process or Playwright | New |
| `wallaby` 0.31 | Yes | Existing suites | Needs chromedriver or Selenium ([wallaby/README.md:104-109](https://github.com/elixir-wallaby/wallaby/blob/c3be343fce86a2f0c693acdcd97eaabe00227614/README.md?plain=1#L104-L109)) |
| `quickbeam` 0.11 | Yes, inside the BEAM, with a native DOM | Render a Solid bundle with no Node or browser | Not a layout engine ([quickbeam/README.md:1-10](https://github.com/elixir-volt/quickbeam/blob/b403af2382b0311847d9cbb3c574bff9dfda2086/README.md?plain=1#L1-L10)). `UNVERIFIED` with Solid's client runtime |

### 7.2 What the existing libraries offer

All four have one reader: `get_vue/2`, `get_react/2`, `get_solid/2`, `get_svelte/2`. It parses HTML and returns a map (`live_vue/lib/live_vue/test.ex:64-129`). Problems:

- **Full props disappear after an update.** With diffing on, you see the patch, so tests must set `enable_props_diff: false` (`live_vue/lib/live_vue/test.ex:44-58`). **The tested path is then not the production path.**
- **No event helper.** You call `render_hook/3` by hand, with no check that the component can emit that event.
- **No `assert`-style messages** beyond "component not found".

### 7.3 Without a browser

LiveView already supplies the pieces: `render_hook/3` on a view or element ([phoenix_live_view/live_view_test.ex:1030-1046](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/test/live_view_test.ex#L1030-L1046)), `assert_push_event/4` ([phoenix_live_view/live_view_test.ex:1757-1768](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/test/live_view_test.ex#L1757-L1768)) and `assert_reply/3` ([phoenix_live_view/live_view_test.ex:1815-1825](https://github.com/phoenixframework/phoenix_live_view/blob/27cc8be10e7ae89732f61fc6ce948bf9a2be68b1/lib/phoenix_live_view/test/live_view_test.ex#L1815-L1825)).

```elixir
import Gizzard.Test

{:ok, view, _} = live(conn, ~p"/cart")
cart = solid(view, :cart)                       # by declared name or DOM id

assert_props cart, %{currency: "EUR", items: [%{id: 1} | _]}
cart |> emit(:remove, %{id: 1})                 # checks the declared event and payload
assert_props solid(view, :cart), %{items: []}
assert_pushed cart, :flash_item, %{id: 2}
```

What makes this better than a reader:

- **Apply patches.** `solid/2` should replay the prop patches it has seen, using the same rules as the client. Tests then see full props *and* exercise the diff path.
- **`emit/3` resolves handlers.** If the prop is a `%JS{}` push, use its event name, value and target.
- **Undeclared events fail** with the list of declared ones.
- **Shared fixtures.** Run the Elixir and TypeScript patch code against the same JSON cases, so the two implementations cannot drift.

### 7.4 With a browser

- Emit a readiness marker after hydration, such as `data-gizzard-ready`, so tests wait on it and not on a timer.
- Ship a small `Gizzard.Test.Browser` with `await_solid/2` for `phoenix_test_playwright`, as an optional dependency.
- Keep roles and labels intact in SSR output. Playwright locators depend on accessible names.

---

## 8. Opportunities, ranked

"New" means I found no equivalent in live_vue, live_react, live_svelte or live_solidjs at the pinned commits.

| # | Idea | Feasibility evidence | Risk |
|---|---|---|---|
| 1 | **Declared components with native call-site checks.** One declaration gives `attr`, docs and reflection. New | Ran E1 on LiveView 1.2 | Low. Uses only `use Phoenix.Component` |
| 2 | **One encoder, safe by default, Ash-aware, on every path to the browser.** Allow-list, no struct fallback. New | Ran E6 and E7; `ash_rpc` does the same for RPC | Low. Must cover `push_event` and SSR too |
| 3 | **Diff against the last encoded props, never `__changed__`.** Removes the live_vue#160 class of bug | Source in §2.2; live_svelte already keeps snapshots in part | Medium. Costs server memory per island; measure it |
| 4 | **Typed events in both directions.** Generated `push_*` functions checked by the Elixir compiler; client events cast in a hook. New | Ran E2; hook contract in §2.4 | Medium. Hooks do not cover LiveComponent targets |
| 5 | **TypeScript types generated on compile**, with `--check`. New | `after_compiler` and Mix listeners are documented; typelizer and ash_typescript both ship `check` | Low |
| 6 | **Ash forms as a first-class prop**, nested forms and unions included. New | Every needed function is public (§5.1) | Medium. Largest piece of client work |
| 7 | **Test helpers that replay patches and check events.** New | `render_hook`, `assert_push_event` exist | Low |
| 8 | **Inline Solid through `ColocatedJS`**, no private API and no writes to `assets/`. New | Documented `extension` and `manifest` options (§2.7) | Medium. Vite resolution is unverified |
| 9 | **Props validated at runtime in dev and test**, covering what `attr` cannot see. New | typelizer does this for Inertia | Low. Compile it out in prod |
| 10 | **`mix gizzard.doctor`, JSON introspection, sub-rules and a skill.** Only live_vue ships any rules | `usage_rules` supports all of it (§6.2) | Low |
| 11 | **`JSON` instead of Jason** in Gizzard's own paths. live_svelte already uses `:json` | Ran E5 | Low. Gain is one fewer dependency, not speed |
| 12 | **SSR and tests inside the BEAM** with QuickBEAM. live_vue already uses it for SSR (`live_vue/lib/live_vue/ssr/quick_beam.ex`) | Exists for Vue | High for Solid until prototyped |

**Suggested order.** Items 1, 2 and 3 fix the data model and are hard to add later. Items 4, 5, 7 and 9 all read the same declaration, so they follow cheaply. Item 6 depends on 2 and 4. Prototype 8 and 12 before promising them.

**Deliberately not recommended**

- **A Spark DSL for the core.** It ties every user to Ash's toolchain, and its editor completion works only in ElixirLS (§3).
- **Compilation tracers.** `@after_verify` does the job with less build cost (§1.3).
- **Building on `Phoenix.Component.MacroComponent` now.** Wait until it is public (§2.7).
- **Reading types from `@spec`.** Typespecs are due to be phased out (§1.1).

---

## 9. Not verified

| Claim | Fastest check |
|---|---|
| vite-plugin-solid compiles `.tsx` under `_build/phoenix-colocated` | Prototype one inline component |
| Solid's client runtime or SSR bundle runs in QuickBEAM | Load a compiled bundle and call render |
| Change-tracking behaviour for expression props, by my own run | Run the script in live_vue#160. My attempt was blocked by this machine's command guard, so §2.2 rests on source plus that issue |
| Results of E1 to E7 on LiveView 1.2.18, Ash 3.42.1 and ash_phoenix 2.3.27 | Rerun with the pinned versions |
| `JSON` vs Jason with consolidated protocols | Benchmark inside a release build |
| `original_value` reaching a client from an embedded attribute | Repeat E6 with an embedded resource and a field policy on it. Source supports it; E6 used a plain attribute, where it was `nil` |
| Memory cost of keeping encoded props per island | Measure with 1,000 rows and 100 sessions |
