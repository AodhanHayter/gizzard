# Gizzard core design

## 1. A reading queue

A reader types a title, sees validation errors, and adds a book without leaving the page. LiveView owns the queue. Solid owns the unfinished edit and the announcement after a save.
The queue lives for one LiveView process. This example needs no database table.

This is the proposed interface, including the forms layer. Start in a Phoenix app with Ecto and `phoenix_ecto`.

```sh
mix igniter.install gizzard
mix gizzard.gen DemoWeb.Islands queue
```

Put the contract in `lib/demo_web/islands.ex`. The generated file paths are relative to `assets/`.

```elixir
defmodule DemoWeb.Islands do
  use Gizzard.Components

  island :queue, from: "islands/Queue.tsx" do
    prop :books, {:list, %{id: :integer, title: :string}}
    prop :limit, :integer, default: 10
    prop :form, {:form, %{title: :string}}
    event :validate, {:params, :form}
    event :add, {:params, :form}, reply: %{reset: :boolean}
    push :added, %{title: :string}
  end
end
```

Run `mix compile`. In `assets/islands/Queue.tsx`, import the generated contract as a type. Read the props through `p`. A copy of `p.books` made during setup would miss later replacements.

```tsx
import { createSignal, For } from "solid-js";
import { useLive, useLiveConnection, useLiveEvent } from "gizzard";
import { useLiveForm } from "gizzard/form";
import type { Queue } from "../gizzard.gen";

export default function ReadingQueue(p: Queue["props"]) {
  const live = useLive<Queue>();
  const connection = useLiveConnection();
  const [notice, setNotice] = createSignal("");
  useLiveEvent(live, "added", e => setNotice(`Added ${e.title}`));
  const form = useLiveForm(live, () => p.form, {
    changeEvent: "validate", submitEvent: "add"
  });
  const title = form.field("title");

  return (
    <section>
      <ol><For each={p.books}>{book => <li>{book.title}</li>}</For></ol>
      <form onSubmit={e => {
        e.preventDefault();
        void form.submit().catch(() => setNotice("Could not confirm the save. Check the list."));
      }}>
        <label for={title.id}>Book title</label>
        <input {...title.inputAttrs()} />
        <span id={`${title.id}-error`}>{title.errorMessage()}</span>
        <button disabled={!connection.connected() || form.isSubmitting() || p.books.length >= p.limit}>
          Add book
        </button>
      </form>
      <p role="status">{notice()}</p>
    </section>
  );
}
```

In `lib/demo_web/live/queue_live.ex`, bind the contract to this view. The two event functions receive the island ID, string-keyed params and the ordinary LiveView socket. The ID comes from
the browser. It identifies a destination, not a reader or a database record.

```elixir
defmodule DemoWeb.QueueLive do
  use DemoWeb, :live_view
  alias DemoWeb.Islands
  use Gizzard.Events, for: [{Islands, :queue}]

  @limit 10

  def mount(_params, _session, socket) do
    {:ok, assign(socket, books: [], limit: @limit, form: blank())}
  end

  def render(assigns) do
    ~H"""
    <Islands.queue id="reading" books={@books} limit={@limit} form={@form} />
    """
  end

  def queue_validate("reading", %{"book" => params}, socket) do
    form = to_form(change(params), as: :book, action: :validate)
    {:noreply, assign(socket, :form, form)}
  end

  def queue_validate(_, _, socket), do: {:error, :invalid, socket}

  def queue_add("reading", %{"book" => params}, socket) do
    books = socket.assigns.books
    cs = change(params)
    cs = if length(books) >= @limit,
      do: Ecto.Changeset.add_error(cs, :title, "queue is full"), else: cs

    case Ecto.Changeset.apply_action(cs, :insert) do
      {:ok, %{title: title}} ->
        book = %{id: length(books) + 1, title: title}
        socket = socket
          |> assign(books: books ++ [book], form: blank())
          |> Islands.push_queue_added("reading", %{title: title})
        {:reply, %{reset: true}, socket}

      {:error, invalid} ->
        {:reply, %{reset: false}, assign(socket, :form, to_form(invalid, as: :book))}
    end
  end

  def queue_add(_, _, socket), do: {:error, :invalid, socket}

  defp blank, do: to_form(change(%{}), as: :book)

  defp change(params) do
    {%{title: ""}, %{title: :string}}
    |> Ecto.Changeset.cast(params, [:title])
    |> Ecto.Changeset.validate_required([:title])
    |> Ecto.Changeset.validate_length(:title, max: 120)
  end
end
```

Add `live "/queue", QueueLive` inside the existing `scope "/", DemoWeb` with `pipe_through :browser`. Open `/queue`. The submit sends `add` through the same typed emitter as a call to
`live.emit("add", {book: {title: "Piranesi"}})`. The reply commits the new empty baseline. The separate `added` event announces the title only in `reading`. Losing the announcement cannot lose the book.

For this single declaration, `assets/gizzard.gen.ts` contains:

```ts
import type { Form, Params } from "gizzard/form";
import type { Component } from "solid-js";

type QueueFormInputs = { title: string };
export type Queue = {
  props: {
    books: { id: number; title: string }[];
    limit: number;
    form: Form<QueueFormInputs>;
  };
  events: {
    validate: { input: Params<QueueFormInputs>; reply: null };
    add: { input: Params<QueueFormInputs>; reply: { reset: boolean } };
  };
  pushes: { added: { title: string } };
};
export type QueueImplementation = Check<typeof import("./islands/Queue").default>;
type Check<T extends Component<Queue["props"]>> = T;
```

The compiler cannot infer the root name `book` from a runtime `to_form`. `Params<T>` accepts a string
root plus optional `_target`. The view still pattern matches the expected name. The server default makes
`limit` optional in HEEx and present in Solid.

### Five failures

The messages below specify the significant diagnostic lines, without terminal colors or code frames. The first two are LiveView's own messages, with names substituted from experiment E1.
The `GZ` messages are proposed golden outputs, not claims about a released compiler.

```heex
<Islands.queue id="reading" books={@books} form={@form} limti={3} />
<Islands.queue id="reading" books={@books} form={@form} limit="3" />
```

```text
warning: undefined attribute "limti" for component DemoWeb.Islands.queue/1
warning: attribute "limit" in component DemoWeb.Islands.queue/1 must be an :integer, got: "3"
```

A declaration `island :queue, from: "islands/Queu.tsx" do ... end` names an unknown implementation.

```text
** (CompileError) lib/demo_web/islands.ex:4: GZ101 unknown component DemoWeb.Islands.queue: assets/islands/Queu.tsx does not exist. Set from: "islands/Queue.tsx".
```

An unknown HEEx tag is also an ordinary missing function. For an imported `<.quue />`:

```text
** (CompileError) lib/demo_web/live/queue_live.ex:12: undefined function quue/1 (expected DemoWeb.QueueLive to define such a function or for it to be imported, but none are available)
```

Delete both `queue_add/3` clauses but keep the binding on line 4:

```text
** (CompileError) lib/demo_web/live/queue_live.ex:4: GZ202 unhandled event DemoWeb.Islands.queue.add. Define def queue_add(id, params, socket) in DemoWeb.QueueLive.
```

Pass `%Demo.Book{}` instead of a map as `@books`' first row without opting into encoding:

```text
** (Gizzard.EncodeError) GZ301 DemoWeb.Islands.queue#reading books[0]: cannot encode Demo.Book. Add @derive {Gizzard.Encoder, only: [:id, :title]} before defstruct or pass Map.take(book, [:id, :title]).
```

This last error is at render time. So is `limit={Integer.to_string(@n)}`. Elixir 1.20 does not see through HEEx's function capture (E3). A struct's runtime type cannot in general be known at compile time.

## 2. One contract, two compilers

The declaration in the web app is the source of truth. It says what may cross the wire, including which fields of a richer server value the browser can see. TSX implements that contract. The file
name does not register a component. Two modules can use `Queue.tsx` without sharing a contract.

Citations below are relative to `docs/research/`. **E** means `prior-art/elixir-landscape.md`, **C** means `prior-art/client-landscape.md`, **H** means `experiments/hydration.md`.
**S**, **V**, **R** and **L** mean `prior-art/live_solidjs.md`, `live_vue.md`, `live_react.md` and `live_svelte.md`, respectively. `README.md` records the scope and pins. H supersedes the
unverified hydration predictions in README and C §2.7. Sections without evidence describe design decisions.

1. `use Gizzard.Components` uses `Phoenix.Component`. The module that *quotes* component definitions
   also uses it, so the quoted `def` is LiveView's declarative `def`, not `Kernel.def` (E §2.1, E1).
   Parse literal declarations once. Reject duplicates, reserved names, invalid defaults, unsafe paths,
   unsupported types and incompatible list keys at the declaration line. Expand module aliases there.
2. Emit native `attr`, `slot`, a function component, a private host template, push functions and
   `__gizzard__/0` metadata. Use `@external_resource` for each TSX file. Store project-relative
   source locations. An Ecto projection is explicit. An Ash projection resolves its selected fields
   against `Ash.Resource.Info` and `Ash.Info.Manifest` (E §§3–5). No code reads a TS compiler AST.
3. `use Gizzard.Events` records literal bindings in the LiveView. `@before_compile` checks that each
   required public handler exists with `Module.defines?/3`. Reject colliding handler names. Generate a
   closed dispatch table and one `on_mount` hook. No analysis of `handle_event/3` source or catchalls.
   A binding introduces a compile dependency on its declaration. No dependency runs the other way.
   On mount, call `attach_hook(socket, :gizzard, :handle_event, &dispatch/3)`. No lifecycle hook runs on a LiveComponent.
4. A Mix compiler after `:app` reads this app's compiled module list, not just loaded modules. It
   selects modules with the generated metadata, sorts by fully qualified name and rebuilds both files
   even on a no-op compile if missing. Write changed bytes only, by atomic rename, manifest last.
   The second file, `assets/gizzard.gen.json`, maps qualified names to literal paths, prop keys,
   list identities, slot names, event schemas and a contract digest. No server values.
5. Vite resolves `virtual:gizzard` from that manifest and emits the same registry for browser and SSR.
   Watch manifest replacements. Changes to schema or membership reload the page. TSX edits use HMR.
   A same-basename collision gets distinct module-qualified TS aliases. For stable imports always
   expose a `Contracts` type indexed by qualified name when multiple modules contribute.

For example, the native lowering of the first two props is:

```elixir
attr :books, :list, required: true
attr :limit, :integer, default: 10
```

A generated push has an actual pattern and guards, not just a typespec. The runtime walker still checks extra keys, nested fields and values that Elixir infers as `dynamic()` (E §1.1, E2).

```elixir
def push_queue_added(socket, id, %{title: title} = body)
    when is_binary(id) and is_binary(title) do
  Gizzard.Dispatch.push(socket, __MODULE__, :queue, id, :added, body)
end
```

Commit the generated files. In CI, prevent the automatic writer from repairing a stale checkout before the comparison. `--check` also rejects deleted components still in the manifest.

```sh
GIZZARD_CHECK=1 mix compile --warnings-as-errors
mix gizzard.gen.types --check
(cd assets && npm exec -- tsc --noEmit)
mix test
```

The task sets check mode *before* asking Mix to compile. A mismatch returns a compiler diagnostic with the declaration location and `mix gizzard.gen.types` as the fix. The digest covers normalized
wire metadata, not absolute paths or timestamps. The browser refuses a different contract, even if an old chunk still exports a function of the same name. Deployment uses one build for both outputs.

## 3. Public interface

Core means phases P1–P3. Later means an additive layer, not optional parity. Only the names below are public. Examples use `Queue` as the contract type and `live` as `Live<Queue>`.

### Elixir

| Phase | Signature | Contract |
|---|---|---|
| Core | `use Gizzard.Components` | Set up native function components and import the declaration macro. |
| Core | `island(name, from: path, do: block)` | Declare one snake-case function and one TSX default export. Later `from: {:colocated, name}`. |
| Core | `prop(name, type, opts \\ [])` | Required unless `default:` or `required: false`. `values:` restricts literals. `key:` selects list identity. `once: true` freezes a value per connected mount. |
| Core | `event(name, input, opts \\ [])` | Declare an inbound event. Omit `reply:` for a null reply. |
| Core | `push(name, shape)` | Declare an outbound event and generate a checked sender. |
| Later | `slot(name, opts \\ [])` | Native slot with optional `required: true`. `:inner_block` becomes `children`. |
| Later | `command(name, input)` | Declare an HEEx `on_<name>` JS attribute and a typed TS callback of that name. |
| Core | `Module.name(assigns)` | Generated HEEx component. Accept only declared inputs and the controls below. |
| Core | `Module.push_<name>_<push>(socket, id, body) :: socket` | Encode and deliver one scoped push. This is also the action API. |
| Core | `Module.__gizzard__() :: [map]` | Return normalized declarations, including source lines, fields, events and paths. |
| Core | `use Gizzard.Events, for: [{module, name}]` | Bind the specified islands to the current LiveView. No binding needed for display-only islands. |
| Core | `View.<island>_<event>(id, params, socket)` | Return `{:noreply, socket}`, `{:reply, body, socket}` per declaration, or `{:error, :invalid, socket}` / `{:error, :denied, socket}`. |
| Core | `Gizzard.HTTP.init([])`, `call(conn, [])` | Browser pipeline Plug. Mark the HTTP render for controllers, layouts and disconnected views. |
| Core | `Gizzard.Encoder.encode(struct) :: term` | Protocol for explicit projection of user structs. Its output must pass the recursive walker. |
| Core | `Gizzard.EncodeError` | Exception with code, component, path and redacted reason. |
| Core | `Gizzard.Test.island(view_or_html, selector)` | Read current state by `id:` or `name:`. A missing or ambiguous match lists available pairs. |
| Core | `Gizzard.Test.emit(view, id, event, payload)` | Send the real declared hook event and return `render_hook` output. |
| Later | `Gizzard.SSR.hydration_script(assigns)` | Emit the Solid bootstrap once in the root head. Optional `nonce` from the app's CSP. |
| Later | `Gizzard.SSR` behavior: `render(request, timeout_ms)` | Return `{:ok, %{html: binary, render_id: binary, modules: [binary]}}` or `{:error, reason}`. |
| Later | `Gizzard.SSR.Vite.render/2`, `Gizzard.SSR.Node.render/2` | Implement the behavior for local development and a release. |
| Later | `Gizzard.SSR.Node.child_spec(otp_app)` | Supervise the Node pool for that release. Apps supervise custom adapters themselves. |

`prop`, `event`, `push` and `command` are forms in the `island` block, not general macros to import elsewhere. `slot` lowers to `Phoenix.Component.slot`. There is no second registry API.

| Phase | Host input | Meaning |
|---|---|---|
| Core | `id` | Stable DOM ID. Default `gz-` plus module and function with dots replaced by hyphens, once per document. Repeated calls supply explicit IDs. |
| Core | `class` | Wrapper class string, default empty. The runtime mirrors changes from the snapshot. |
| Core | `gz_diff` | Boolean, default true. False requests one unsplit full dynamic on change. |
| Core | `gz_debug` | Boolean, default false. Log component, version and changed names, never values. |
| Later | `gz_ssr` | Boolean. Inherit `:ssr` unless given. Requires a configured adapter. |

Reserve these names, `children`, `slots`, generated callbacks and Phoenix bookkeeping keys. Validate spread maps at runtime, including unknown names and missing required values. Never spread
`assigns` or forward unknown attributes. An ID must be unique across layouts, roots and loops.

```heex
<Islands.queue :for={shelf <- @shelves} id={"queue-#{shelf.id}"} {shelf.queue_attrs} />
```

The type expressions below are data. An object shape is closed. A list may be empty.

```elixir
# Core
:string; :boolean; :integer; :float; :json
%{id: :integer, title: :string}
{:list, %{uuid: :string, label: :string}}
{:nullable, :string}
{:async, {:list, :string}}
# Later
{:form, %{title: :string}}
{:params, :form}
{:stream, %{title: :string}}
{:ash, Demo.Post, [:id, :title, :score]}
{:page, {:ash, Demo.Post, [:id, :title]}}
:upload; :js
```

`:json` is recursively safe JSON, not an escape from the encoder. Times and decimals target strings. Use `key: :uuid` for the example list. Objects default to `:id`. Use `key: nil` for explicitly
positional rows. Reject duplicate or missing declared keys. `{:params, name}` refers to a form prop. Later, `prop ... nilify_not_loaded: true` is restricted to nullable Ecto associations in forms.

### Mix and configuration

| Phase | Command or key | Contract |
|---|---|---|
| Core | `mix compile.gizzard` | Post-app compiler, registered by the installer. `GIZZARD_CHECK=1` makes generation read-only. |
| Core | `mix gizzard.gen.types [--check]` | Run the same generator on demand or fail on drift. |
| Core | `mix gizzard.components [--format json]` | Print the reflection data for the app, without starting its services. |
| Core | `mix gizzard.install` | Igniter task invoked by `mix igniter.install gizzard`. Show edits, preserve conflicts, support `--dry-run` and `--yes`. |
| Core | `mix gizzard.gen Module name` | Add one declaration and TSX skeleton, refuse collisions. |
| Core | `mix gizzard.doctor [--format json]` | Check installation and artifacts. Exit nonzero on errors. |
| Later | `config :gizzard, ssr: false` | Runtime default for server rendering. |
| Later | `config :gizzard, adapter: nil` | `Gizzard.SSR.Vite`, `Gizzard.SSR.Node` or an application module. |
| Later | `config :gizzard, otp_app: :demo` | App owning `priv` assets. Installer supplies it. No current-process guessing. |
| Later | `config :gizzard, vite_origin: "http://127.0.0.1:5173"` | Server-side origin of the development renderer, including container deployments. |
| Later | `config :gizzard, gettext_backend: nil` | Optional application backend for form error translations. |

### JavaScript and TypeScript

The Hex package ships compiled ESM and declarations for each entry. No Node imports in the browser
entry. `K` below is a declared event key.
`Target` follows LiveView's `pushEventTo`. `Accessor<T>` is a zero-argument reactive read.

| Phase | Export | Contract |
|---|---|---|
| Core | `gizzard/client`: `start(registry): Promise<void>` | Resolve initial SSR modules, then define the self-starting element once. |
| Core | `gizzard/client`: `hooks: HooksOptions` | Map containing `Gizzard`, the LiveView bridge. |
| Core | `virtual:gizzard`: `default: Registry` | Generated lookup by qualified name. Not a mutable registration API. |
| Core | `gizzard/vite`: `default gizzard(): PluginOption` | No options. Install the Solid transform, manifest lookup and build defaults. Later add the dev SSR endpoint. |
| Core | `gizzard`: `useLive<C>(): Live<C>` | Capture the current bridge in setup. Throw outside an island. |
| Core | `useLiveEvent(live, name, fn): () => void` | Subscribe to a typed scoped push with automatic cleanup. Returns an early unsubscribe. |
| Core | `useLiveConnection(): {connected, state, generation}` | Accessors for connectivity, phase and server generation. |
| Later | `useEventReply(live, name, opts?)` | Return `execute(input)`, `cancel()`, `data()`, `error()`, `isLoading()`. Options: `transform`, `timeoutMs`. |
| Later | `useLiveNavigation(): {patch, navigate}` | Both accept `(url: string, opts?: {replace?: boolean})`. |
| Later | `Link(props): JSX.Element` | `href`, `patch`, `navigate`, `replace` plus ordinary anchor props and children. |
| Later | `useShared<T>(key: symbol, init: () => T): T` | Share a client value within a page. Each SSR render uses a fresh scope. |
| Later | `gizzard/form`: `useLiveForm(live, source, options)` | Own a local edit session over an accessor for `Form<T>`. Options and result in §7. |
| Later | `LiveFormProvider({form, children})` | Provide that session to descendant fields. |
| Later | `useField<T>(path)`, `useArrayField<T>(path)` | Read typed field and collection handles from that provider. |
| Later | `gizzard/upload`: `useLiveUpload(source, {cancelEvent})` | Control a real HEEx file input by upload ref. Return methods and accessors in §7. |
| Later | `gizzard/server`: `render(request): Response` | Synchronous SSR entry for adapters, using the generated registry. |

Core type exports from `gizzard` are `Live<C>`, `LiveProps<C> = C["props"]`, `Json`, `AsyncResult<T>` and `Registry`. Later exports are `LinkProps`, `gizzard/form`'s `Form<T>`, `Params<T>`, `Path<T>`,
`gizzard/upload`'s `Upload` and `Entry`, and `gizzard/server`'s `Request` and `Response`. Use LiveView's own `EncodedJS`, `LiveSocket` and hook types (C §4.7). There is no `live` prop.

```ts
interface Live<C extends Contract> {
  emit<K extends keyof C["events"]>(name: K, body: C["events"][K]["input"]):
    Promise<C["events"][K]["reply"]>;
  readonly el: HTMLElement | null;
  readonly liveSocket: LiveSocket | null;
  pushEvent(name: string, body: Json, callback?: (reply: unknown) => void): Promise<unknown>;
  pushEventTo(target: Target, name: string, body: Json):
    Promise<PromiseSettledResult<{reply: unknown; ref: number}>[]>;
  handleEvent(name: string, callback: (body: unknown) => void): () => void;
  removeHandleEvent(remove: () => void): void;
  upload(name: string, files: File[]): void;
  uploadTo(target: Target, name: string, files: File[]): void;
  exec(command: EncodedJS): void;
}
```

These methods are core. `emit` is for declared events. The untyped operations are for existing Phoenix handlers, uploads and targeted LiveComponents. They do not silently downgrade an unknown
contract event to an ordinary push. Use `.then(callback)` on targeted pushes to inspect all results.

## 4. Module map and ownership

Names with a leading `.` are under `Gizzard`. Modules not in §3 are internal.

| Module | Responsibility | State it owns | Who may call it |
|---|---|---|---|
| App LiveView | Authorize, load, validate and save | Domain assigns, authoritative Ecto/Ash form, stream producer and `allow_upload` config | Phoenix and app |
| `.Components` | Lower contracts to HEEx and ordinary functions | Compile-time declaration list, then immutable module metadata | Declaration modules |
| `.Compiler` | Generate TS and registry input | Generated files for one app | Mix compiler and tasks |
| `.HTTP` | Scope static rendering | One request-local flag, never props or counters | Browser pipeline |
| `.Host` | Encode inputs and choose static or live rendering | None | Generated components |
| `.Instance` (internal LiveComponent) | Compare encoded cells and render the host | Last emitted ordinary prop cells, epoch, version and once values in its socket | `.Host`, LiveView |
| `.Encode` and `.Encoder` | Enforce projection and normalize user structs | None | `.Host`, `.Dispatch`, adapters for forms and streams |
| `.Events` and `.Dispatch` | Validate the inbound table and outbound payloads | Immutable dispatch table on the bound view | View hooks, generated senders |
| `.Stream` | Render a native stream as hidden HEEx rows | None. LiveView owns row DOM and prunes server inserts | Generated component |
| `.SSR` | Apply time budget, telemetry and fallback | None | Static host renderer |
| `.SSR.Node` or `.SSR.Vite` | Run the SSR entry | Worker pool or dev module graph, no user state | `.SSR`, application supervisor |
| `.Test` | Parse snapshots and send real hook events | None | ExUnit |
| `virtual:gizzard` | Bind qualified names to compiled code | Registry and import promises for one build | Browser loader, SSR entry |
| `IslandElement` | Start, update and stop one Solid tree | Root disposer, last applied epoch/version, store setter, stream observer | Browser custom element callbacks |
| `Gizzard` hook | Bind LiveView methods to the element | Phoenix owns the hook instance. The hook owns its current subscription refs | LiveSocket |
| `Live` context | Route calls and expose state | Stable functions, pending replies, connection signal, subscription intents | Descendants of this root |
| `Page` | Share providers without linking island lifetimes | Per-document registry of initialized values and their cleanup | `useShared` |
| `FormSession` | Protect newer edits | Draft, baseline, touched paths, edit numbers, validation queue | Form hooks |
| `Upload` controller | Locate the current Phoenix input | DOM listener cleanups only. Phoenix owns files, transfer and progress | Upload hook |

The server instance does not retain socket assigns from the caller. It receives encoded cells, never the source structs, form closures or streams. The parent renders companion DOM as siblings.
The ordinary prop cells are the last *emitted* values, not an acknowledgement from the browser.

```heex
<.live_component module={Gizzard.Instance} id={@id} template={@template} cells={@cells} />
```

The private template is passed as a local function capture, never a client-supplied MFA. It runs on the internal socket assigns so it can use native
change tracking. It returns a single `solid-island` root. A component gets no process of its own.
LiveView collects its state when the DOM instance goes away (E §2.3). Changing a declaration at
the same ID requires a fresh epoch and a new root. A move of the same element requires neither.

## 5. Wire protocol

### State in HTML, changes on the socket

The host follows H. Here is a complete dead snapshot for a smaller `DemoWeb.Islands.counter` with two props. `c7` stands for the contract digest. Attribute quotes below show decoded JSON
for readability. HEEx escapes the actual bytes. No whitespace is inserted around SSR output.

```html
<solid-island id="counter" class="tile" phx-hook="Gizzard" phx-update="ignore" data-name="DemoWeb.Islands.counter" data-props='{"wire":1,"schema":"c7","epoch":"dead","version":0,"base":null,"snapshot":{"class":"tile","debug":false,"props":[["count",1],["unit","km"]],"slots":{},"commands":{},"streams":{}}}' ssr><b _hk="counter0">1 km</b></solid-island>
```

`ssr` is a plain, presence-only attribute. Omit it and leave children empty on client render. `data-name` is the qualified contract. A live snapshot has a fresh opaque epoch per component
mount and version 1. The client sees this on a second change:

```json
{"wire":1,"schema":"c7","epoch":"b19","version":3,"base":null,"snapshot":{
  "class":"tile","debug":false,"props":[["count",3],["unit","km"]],
  "slots":{},"commands":{},"streams":{}
}}
```

There is **no Gizzard patch variant in wire 1**. `base: null` means independently readable. LiveView already stores the static and dynamic parts of a rendered template in its client.
Use it to transport a patch, and let it assemble a snapshot *before* morphing the DOM. The compiler emits one interpolation per cell inside a single `data-props` value. For example,
the generated HEEx has this form, with the prefix and suffix also covering the other fields:

```heex
<solid-island id={@id} class={@host_class} phx-hook="Gizzard" phx-update="ignore"
  data-name={@name} data-props={@prefix <> @count_cell <> "," <> @unit_cell <> @suffix}
  ssr={@ssr}>{@html}</solid-island>
```

`@count_cell` is the already encoded string `["count",3]`. A missing optional prop occupies a literal `null` cell. `["count",null]` instead means present with value `null`. Both keep the
number and order of dynamic positions fixed. Generate separate cells for class, debug, each slot and command, and the version, too. Construct all JSON punctuation from constants. Use a pair
array for optional props so removal never changes a comma in a neighboring dynamic.

In `update/2`, compare new cells to the instance's retained binaries. `assign/3` changes only unequal cells. Increment the version once if anything changed. A changed `count` sends its cell
and the version, not `unit`. A later identical render sends neither. `gz_diff={false}` selects a single dynamic with the same JSON format. No decoder flag. `once: true` takes the first connected
value, not the dead value. Freeze presence as well as contents until remount or rejoin. Do not use once for authority, policy-sensitive fields, forms or streams.

**NEEDS SPIKE P1.** LiveView 1.2.18 `lib/phoenix_live_view/html_engine.ex:124-157` splits `<>` parts and quoted binaries. S §6 and R §5.1 show the smaller wire for a single interpolation.
Independent filtering of *several* cells within one attribute across a LiveComponent is not proven. If it fails, emit independent `data-g-0`, `data-g-1` snapshot cells with a versioned directory
in `data-props`, then read the complete set after the patch. Keep one encoding, never both.

### Receipt and recovery

1. Parse JSON and validate wire, schema, field names, cell order, shapes and key uniqueness before
   opening a draft. Never build an object by merging untrusted paths. The element ignores attribute
   callbacks on detached clones. On reattachment read the complete current attribute again.
2. In the active epoch, ignore versions at or below the applied high-water mark. Accept *any* higher
   snapshot. If a locked form collapses versions 2 and 3 into 3, both changes are already in 3.
   DOM patches are allowed to coalesce. No cursor refers to a previous value of `__changed__`.
3. Accept the dead snapshot only for startup. Adopt a new live epoch on join, rejoin or a freshly
   mounted instance. Track retired epochs for that element and ignore their late callbacks. Never
   reaccept dead HTML. Cancel pending work on epoch change. Keep local signals on same-name rejoin.
4. On invalid data with a compatible schema, keep the last good state and ask `hook.pushEventTo(el, "gz:sync", {})` for
   the instance snapshot. The target is the LiveComponent root itself. Its `handle_event/3` returns
   `{:reply, %{snapshot: envelope}, socket}` from its saved cells. Require one fulfilled result.
   Guard the reply by hook identity, epoch and high-water mark. Coalesce concurrent requests.
   If a draft throws, discard that root and render once from the validated snapshot instead of
   continuing a half-written store. On unknown schema, failed recovery or a second error, expose a
   local reload button. Do not loop or crash the socket. An unbound element cannot request sync.
5. A skipped *DOM callback* is repairable from the latest attribute. A missing underlying Phoenix
   diff is a different failure. Phoenix owns ordered channel delivery and rejoin. On transport loss,
   wait for its new full render. Never replay mutations. A lost last message on a connection that
   reports no failure and delivers nothing else is not detectable from a version alone.

LiveView 1.2.18 `assets/js/phoenix_live_view/view.ts:382-390,1855-1862` resolves an element target to its closest component. **NEEDS SPIKE P1:** confirm this on a nested live host.
The recovery reply never changes the browser's LiveView diff cache. A transport-level inconsistency
needs a rejoin, not a client write to the attribute.

### Streams without a second stream protocol

Use a real LiveView stream. The generated function renders one hidden sibling *before* the host for each stream prop. It sits outside the ignored root and outside the stateful component. A row
contains only encoded data. The DOM ID remains the exact one assigned by `stream_configure/3`.

```heex
<div hidden id={@id <> "--messages"} phx-update="stream">
  <span :for={{dom_id, row} <- @messages} id={dom_id}
    data-row={Gizzard.Stream.row!(@contract, :messages, row)}></span>
</div>
```

```json
{"streams":{"messages":"chat--messages"}}
```

That is the `snapshot.streams` field. It contains references, never row deltas. Exclude stream props from the ordinary cells. An empty container means `[]`. The client reads direct child order
and `data-row`, adds `__dom_id` from the node ID and reconciles by that key. Reject a user field of the same name. Never assign that ID to the visible Solid row too. A stream needs one consumer
and document-unique IDs, as for a normal HEEx stream. Use a list for two projections of the same data.

LiveView performs indexed insert, existing-row replacement without movement, `update_only`, delete, reset and signed limits. The server retains no historical rows. The client observes child order and
`data-row` mutations and resamples once per patch turn, not once per mutation. Rebind on container replacement. Parse changed elements only. After join read the whole resulting collection, not the
entries from an old connection. Use the same reader for several streams on one host.

For HTTP SSR only, render that same HEEx fragment to iodata once. Read its row attributes with LazyHTML, the same reader as in tests, and pass the materialized array to Solid. Emit the original
fragment and the reference, not another JSON array. The client resolves the reference synchronously before hydration. This follows LiveView's rule that the initial disconnected render does not apply
limits (`phoenix_live_view.ex:1926`). No access to private `LiveStream.inserts` or `deletes`.

**NEEDS SPIKE P1/P4.** Compare against native visible streams under locks, including delete and reset, not just inserts (L §5.3, C §§4.3, 4.6). A missed observer notification heals by rereading the DOM.
If Phoenix itself loses rows under a lock, move the *connected* companion outside that lock with `<.portal>` to a view-owned target, and repeat the trace before shipping. If no trustworthy current
projection exists, show reload and remount from the app's initial query. A pruned stream cannot be reconstructed from `gz:sync`. Never turn that reply into an empty reset. No promise of replay for
transient PubSub messages. Missing deletes are native no-ops, not invented client warnings.

### Events, commands and slots

```json
{"event":"gz:emit","value":{"component":"DemoWeb.Islands.queue","id":"reading","name":"add","body":{"book":{"title":"Piranesi"}}}}
{"ok":true,"body":{"reset":true}}
{"ok":false,"error":"invalid"}
{"event":"gz:push:reading","value":{"component":"DemoWeb.Islands.queue","name":"added","body":{"title":"Piranesi"}}}
```

These are the event name and value passed to Phoenix, not new channel frames. `gz:emit` uses `pushEvent`, which targets the owning LiveView, not the internal component. An `:handle_event`
hook matches the reserved name, finds the bound declaration, validates exact string keys and types, then calls the generated dispatch clause. It halts with a normalized reply, including `body: null`
for `:noreply`. Other Phoenix events continue untouched (E §2.4). Unknown names, bad payloads and denials never call an arbitrary function. Never create atoms from the wire. The app authorizes each
operation from the socket. Missing binding is an installation error, not permission to call a handler.

The sender calls `push_event/3` after projection. Both pushes and replies use string keys before Phoenix serialization, including in tests. `handleEvent` is global (C §4.2), so listeners
match both the document-unique ID in the name and the qualified component in the value. Use the
same dispatch for server actions. Pushes are notifications, not replicated state. For native
`phx-click`, `phx-value-*`, `lv:clear-flash` and LiveComponent targets, use Phoenix as usual.

```elixir
command :pick, %{id: :integer}
```

```heex
<Islands.picker id="p" on_pick={JS.push("pick", value: %{choice: "$event.id"})} />
```

```json
{"commands":{"pick":[["push",{"event":"pick","value":{"choice":"$event.id"}}]]},"slots":{"footer":"<small>Résumé 中</small>"}}
```

`p.on_pick({id: 7})` reads the *current* command, substitutes a whole string `$event` or `$event.<declared path>` only at leaves of a push value, and executes the entire sequence with
`hook.js().exec`. Missing value uses the body. Never substitute into selectors, command names, targets or executable text. No evaluation. Non-push actions retain order. `JS.to_encodable/1` is
public, but its representation is opaque. Keep push substitution in one guarded codec with fixtures from LiveView 1.2 and latest, refuse unknown shapes and never unpack ordinary `:js` props for exec.

`render_slot` plus `Phoenix.HTML.Safe.to_iodata` produces UTF-8 for each declared slot. The snapshot carries that trusted HEEx output, never an arbitrary prop interpreted as HTML. Missing
slots are absent, empty map `{}`. Pass `children` and `slots.footer` as zero-argument functions returning the same `<gz-slot>` wrapper on server and client. Update its HTML only on byte changes.
Remove the wrapper on removal. This supports function components and delegated `phx-click`, not nested stateful hooks, `:let` callbacks or scripts. Do not place a block slot in a restricted HTML
context such as `tbody`. Native DOM projection is a separate experiment, not a second slot API.

## 6. Encoding is a projection, not a JSON implementation

All outbound paths call `.Encode.project!(type, value, path)` before comparison or serialization. Its result contains only UTF-8 strings, string-keyed maps, lists, finite numbers, booleans and nil.
That includes SSR input, rows, form values, commands, sync, scoped pushes and replies. Use Elixir `JSON.encode!` for cells and HEEx attribute escaping. Pass plain terms to Phoenix, whose serializer
may be Jason (E §1.2, E5). Do not interpolate JSON into a script or use `raw` for an attribute.

```elixir
defmodule Demo.Book do
  @derive {Gizzard.Encoder, only: [:id, :title]}
  defstruct [:id, :title, :reader_token]
end

require Protocol
Protocol.derive(Gizzard.Encoder, Vendor.Book, only: [:id, :title])

defimpl Gizzard.Encoder, for: Demo.Money do
  def encode(m), do: %{amount: Decimal.to_string(m.amount), currency: m.currency}
end
```

Validate derive names at compile time. `only:` is mandatory. Run even custom results back through the walker. Reject self-return, excessive nesting and undeclared structs with a path, not `inspect`
of the value. Treat serializers as trusted application code, not a substitute for authorization.

| Value | Wire rule |
|---|---|
| `nil`, booleans, strings, finite floats | JSON equivalents. Validate UTF-8 and nullability. |
| Integers | Require the JS safe range. For larger identifiers require an explicit decimal string at the call site. |
| Atoms | Convert ordinary atom values to strings for JSON output only. Never intern input. |
| Maps and lists | Check structs first. Accept only atom/string keys, reject normalized duplicates and `__proto__`, `prototype`, `constructor` recursively. Check every member. |
| Date, Time, NaiveDateTime, DateTime | Corresponding `to_iso8601/1` string. Decimal uses `Decimal.to_string(d, :normal)`. |
| Tuple, pid, function, port, ref, arbitrary binary, unknown struct | Fail at the path. No blanket `Map.from_struct`, JSON protocol fallback or automatic enumeration. |
| Plain structs and Ecto schemas | Derive or implement the protocol. Never select `__meta__`. Select embeds and loaded associations explicitly and recurse. Unloaded selection raises with the preload to add. |
| `@flash` | Ordinary map. Empty `{}` deletes previous keys. No merge. |
| `AsyncResult` | `{ok,loading,failed,result}`. Convert `ok?` and loading to booleans, failure to `null` or `"failed"`, encode result if present. Preserve prior success during reload. Never send exit reasons. |
| `%Phoenix.LiveView.JS{}` | Only in declared command positions. Use `JS.to_encodable/1`, then project every nested argument. No encoding raw structs through Phoenix's JS encoder. |

For closed shapes, check exact keys after explicit projection. Do not silently drop a misspelled key. A plain `:json` map is an explicit choice to expose its keys, not a secret detector. Gizzard
cannot protect a separate app call to `Phoenix.LiveView.push_event/3`, native JS attributes or HTML the app marked safe. The guarantee applies to every path the library originates.

### Ash

Enable the adapter only when Ash is installed. Detect resources with `Ash.Resource.Info.resource?/1` before custom protocol dispatch. Require `{:ash, Resource, fields}`. Resolve only the selected
intersection with `public_fields/1`. Reject private or unknown selections when compiling. Check nested relationships with their own selection, not a recursively open map.

```elixir
prop :feed, {:page, {:ash, Demo.Post, [:id, :title, :word_count, :comment_count]}}
```

`word_count` can be a declared public calculation and `comment_count` a public aggregate. Read loaded named fields from the record. Never dump the `calculations`, `aggregates`, metadata or
ad hoc load maps. Drop `%Ash.NotLoaded{}` with a development `load:` hint. Omit forbidden fields without ever traversing `%Ash.ForbiddenField.original_value`. Do this before deriving or generic
map handling, also inside embeds. A sentinel without a containing field to omit is an error. Mark potentially missing fields optional in TS. A selected loaded nil remains `null`.
If a list's identity is unavailable, reject that list rather than assigning state to the wrong row.

Unwrap `Ash.CiString` to a string. Encode unions as `{type,value}` after projecting the selected variant. Manifest types determine precision and nullability. Unsupported types need a developer
projection, not `any`. Neither the encoder nor the generator calls `Ash.load`.

```json
{"results":[{"id":"a","title":"Notes","comment_count":2}],"hasMore":true,"count":null,"limit":20,"offset":0}
```

Build Offset and Keyset pages by hand. Keyset drops `offset`. Supply authorized navigation URLs separately from `page_link_params/2` when safe. Request cursors are not next-page tokens and can
contain sort values. `results: null` is valid for a page split from a stream. Never encode `rerun`, actor, query, options or changeset. `keep_live` updates use normal props. Render a loading branch
for `:loading`. Treat PubSub notifications as invalidations. Refetch with the current actor and policies before sending anything. A read with `authorize?: false` cannot be repaired here (E §§5.2–5.6).

### Forms and uploads

A form declaration is a field allow-list, not permission to serialize all form data. Use a single form shape regardless of source. Current values are *input* values. Invalid numeric text must survive
validation. Generate corresponding string input types or explicit input unions, not database types.

```json
{"name":"book","id":"book","values":{"title":""},"errors":{"title":["can't be blank"]},"valid":false,"hidden":{},"hints":{}}
```

- Map-backed `to_form` reads only named fields and visible errors. For Ecto changesets, choose
  change, submitted param, then data by key presence, not truthiness. Project embeds and associations
  recursively. Drop `:delete` and `:replace` children from both values and errors. Align errors by
  surviving index, including empty entries. A cleared singular relation yields nil, not recursion. For a non-null text input, normalize an empty nil input to `""`.
  Hide errors until an action is set. Raise for an unloaded requested association with preload
  advice, or use the explicit nullable form rule. Interpolate safe validation options. With Gettext,
  use domain `errors` and plural translation for `count`.
- Accept `%AshPhoenix.Form{}` directly or as `Phoenix.HTML.Form.source`. Use `value/2`,
  `errors(for_path: :all)`, `hidden_fields/1`, `input_validations/3` and the nested form tree.
  Check field visibility and sentinel values before reading a fallback. Only selected public
  inputs and explicitly selected permitted primary keys can round-trip. Allow `_form_type`,
  `_touched`, `_index`, `_union_type` as structural hidden fields. Keep them at their own path.
  Map nested errors to the same indexes as values. Do not send raw error vars, `opts`, `source`,
  `data`, context or credentials. Sensitive inputs can be submitted but are never echoed.
  Reject an unsupported form source. E §§5.1, 5.3, E6–E7 and R §5.8 document why.
- For `:upload`, project `ref`, `name`, `accept`, `max_entries`, `max_file_size`, `auto_upload`,
  `entries` and `errors`. Each entry gets `ref`, `name` from `client_name`, `type` from
  `client_type`, `size` from `client_size`, `progress`, `done`, `valid`, `errors`. Keep config errors
  as `{ref,code}` objects and group them by entry too. Never send file bytes, paths, storage
  credentials or external uploader metadata. Vary types only with the actual projection.

## 7. Client runtime

### Start and stop (H, C §§1.2, 2.3, 2.7, 4.1)

The app entry runs as a deferred module, after parsing the document. Install the bridge before connecting. A failed component import must not prevent the rest of the page from connecting.

```ts
import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";
import { hooks, start } from "gizzard/client";
import registry from "virtual:gizzard";

const csrf = document.querySelector<HTMLMetaElement>('meta[name="csrf-token"]')?.content;
const liveSocket = new LiveSocket("/live", Socket, {hooks, params: {_csrf_token: csrf}});
try { await start(registry); }
catch (error) { console.error("GZ401: island startup failed", error); }
finally { liveSocket.connect(); }
```

`start` resolves every SSR-marked module with bounded, independent imports *before the first* `hydrate` call. It then defines `solid-island`. All existing elements upgrade synchronously in
one turn. The module resolver must not `await` inside that hydration pass. A component that missed the deadline becomes client-only. Never reset Solid's private hydration flags. Register the element
once, also under HMR. Do not let a throwing eager component module abort evaluation of `app.ts`: the registry stores import functions, not imports with top-level side effects (C §2.8, V §5.3).

`connectedCallback` reads the dead snapshot and any preceding stream containers. Construct the bridge and store before any client-only import. With `ssr`, use `hydrate(code, el, {renderId: el.id})`.
Without it, call `render(code, el, undefined, {renderId: el.id})`. Consume the marker once. If the bootstrap is absent, report `GZ402: put <Gizzard.SSR.hydration_script /> before the app module in the root head`.
On failure clear the bad HTML before rendering once. Never append a duplicate. Do not hydrate a newly patched host, a portal arriving after startup or a reconnect.

`attributeChangedCallback` observes `data-props`. Apply §5 even if the hook has not mounted yet. The hook's `mounted` lends methods, binds pending listeners and rereads live state. `destroyed`
revokes just that hook. `disconnectedCallback` queues a microtask. If `isConnected` is still false, dispose the root, release observers and subscriptions, cancel timers and invalidate imports and replies.
An element removed during join needs no hook to clean up. A move keeps its owner. No wait for `phx:page-loading-stop`. H tested both cases. An actual DOM removal after a transition is the cutoff.

### One root, one store (C §§2.1–2.4, 3.1–3.3, S §§12.1–12.4)

The tree is a function. Create all JSX inside the render or hydration callback. The SSR entry uses the same function. A context read happens during setup, not at click time.

```tsx
const code = () => (
  <Errored fallback={(_error, retry) => <button onClick={() => retry()}>Retry panel</button>}>
    <Loading fallback={<span role="status">Loading</span>}>
      <LiveContext value={bridge}><Component {...props} /></LiveContext>
    </Loading>
  </Errored>
);
```

Add `onError` at the root as a last resort. Report a redacted diagnostic on the affected host. Catch event handler promise failures separately. A boundary cannot catch detached work. Never let a
reporter throw. Solid shares a scheduler across roots. C §2.4 reproduced both a permanent halt after an uncaught error and a sibling waiting on an async memo. Flush between island updates.

```ts
setProps(draft => {
  for (const k of removed) delete draft[k];
  for (const [k, value] of changed) {
    const old = draft[k];
    if (compatible(old, value, keys[k])) reconcile(value, keys[k])(old);
    else draft[k] = value;
  }
});
flush();
```

`compatible` means two arrays with the same key policy or two objects of the same identity. For a changed object ID, scalar, null or kind change, replace. Do not reconcile the props root.
Use `reconcile(rows, "__dom_id")` for streams. Store proxies retain object identity, so `<For>` keeps existing nodes on reorder. For nested collections with distinct keys, reconcile at their
own declared collection boundary, not with an inherited unrelated key. A positional list uses `null`. Apply stream resampling and any pending ordinary cells together when a patch affects both.

### Connection, sharing and optimistic actions (C §§1.3, 2.5, 2.8, 4.1–4.4, 9)

The stable `Live` object looks up a revocable hook reference on invocation. `useLiveEvent` registers an intent at setup and `onCleanup` removes it. `handleEvent` returns an idempotent removal function
that wraps the Phoenix ref. On a new hook, detach old refs before rebinding. Connection states are `starting`, `connected`, `disconnected` and `static`. A dead root layout or controller stays static:
a mounted hook alone is insufficient. Require a live epoch and a bound hook. Update reactive state on `disconnected` and `reconnected`. `generation()` changes on a new server epoch, including crashes.

SSR creates inert subscriptions and imperative no-ops. No server I/O during render. A typed mutation needs a live connection: reject `emit` before sending if none exists, never fabricate a successful
reply. Keep mutation buttons disabled until connected. Use the Promise hook API and `snapshot` store values before sending. Resolve `emit` only on `ok: true`. Reject malformed replies, denials, timeout,
disconnect and teardown. `useEventReply` tracks one execution at a time, rejects a second as busy, applies the optional transform and clears loading in `finally`. Cancellation ignores late completion.
It does not undo a server transaction. An absent timeout uses Phoenix's own timeout.

```tsx
const [rows, edit] = createOptimisticStore(() => p.books, []);
const hide = action(function* (id: number) {
  edit(draft => {
    const i = draft.findIndex(row => row.id === id);
    if (i >= 0) draft.splice(i, 1);
  });
  yield live.emit("remove", {id});
});
```

This variant declares `event :remove, %{id: :integer}`. A rejected action drops the overlay. Ordinary hook pushes apply the diff before their Promise resolves. Under an ancestor lock use
`until(() => !p.books.some(row => row.id === id))` inside the action after success, with a bounded abort on disconnect or timeout. Never write optimistic edits into the server store.

For shared state allocate one registry per document, not per JS module on the server. A key maps to a value initialized under a page `createRoot` via `runWithOwner`. Island roots stay independent.
Dispose shared allocations on final release after the move microtask. Keep the registry for sticky survivors. Do not put per-user data there across navigation. SSR creates fresh values per render,
so initializers must be deterministic and not depend on sibling render order. No reliance on `render({owner})` (C §§2.3, 2.5). **NEEDS SPIKE:** cleanup and context lifetime under sticky navigation.

```ts
const theme = useShared(Symbol.for("demo.theme"), () => createSignal("light"));
```

### Forms (C §§1.2, 2.1, 4.2–4.4, E §5.1, S §12.4, L §5.10)

`useLiveForm(live, source, {submitEvent, changeEvent?, debounceMs?, validateOn?, prepareData?, timeoutMs?})` uses `submitEvent` explicitly. No `changeEvent` means no network validation. Defaults are 300 ms,
`"change"`, identity and the Phoenix timeout. `"blur"` validates touched fields on blur. `prepareData(params)` transforms the nested string-keyed body before validation and submission.

```tsx
const name = form.field("owner.name");
const lines = form.fieldArray("lines");
<input {...name.inputAttrs({id: "owner"})} />
<input {...form.field("published").inputAttrs({type: "checkbox"})} />
<input {...form.field("tags").inputAttrs({type: "checkbox", value: "fiction"})} />
```

`field(path)` returns `id`, `value()`, `errors()`, `errorMessage()`, `isValid()`, `isDirty()`, `isTouched()`, `blur()`, `inputAttrs(opts?)`, `field(path)` and `fieldArray(path)`. Generate typed
paths such as `lines[0].qty`. Bind reactive getters, not snapshots. Respect explicit input IDs, scope default IDs to the island, and emit `aria-invalid` and `aria-describedby` using the actual ID plus
`-error`. Use `book[owner][name]`, not `book[owner.name]`. Encode grouped checkboxes with `[]`. Array handles add `fields()`, `add(value)`, `remove(index)` and `move(from,to)` and keep local row
identity, hidden fields, touched paths and errors aligned. A hybrid HEEx form uses just native input names under `phx-change`, not a second nested form or a parallel `useLiveForm` submission.

The session exposes `initialValues()`, `isValid()`, `isDirty()`, `isTouched()`, `isValidating()`, `isSubmitting()`, `submitCount()`, `submit()` and `reset()`. The submit handler in §1 replaces the
old directive. Internally:

1. Record the current form cell revision and edit number in each Promise closure. A cell revision advances on a changed form cell, not on unrelated props. Keep at most one validation in flight. Use a two-function `createEffect` on the revision, not just `() => p.form`, whose proxy may never change.
2. Increment a local edit number on each input. Record the last edit per path. Debounce the latest
   change. Include `_target: ["book","lines","0","qty"]`, `_unused_` markers for untouched inputs,
   and the allowed hidden keys at each level. Validate allowed paths, depth and index bounds before
   calling the server handler. Params stay string keyed. Never trust hidden identifiers.
3. While a validation is pending, retain incoming server values as a candidate, not a discarded
   update. Apply errors only to fields with no newer edit. On acknowledgement consume the newest
   candidate for covered paths. If no prop changed, consume the current form snapshot. Drain the
   latest queued edit. `isValidating` spans debounce through acknowledgement, including failures.
4. `submit()` cancels the timer, waits for a previous validation to settle, then sends the latest
   params. It returns the declared reply. On `reset: true`, take confirmed server values as the new
   baseline, preserving any still newer edits. `reset()` restores baseline and clears errors, touched
   flags and count. On failure preserve the draft and show retry. Discard stale callbacks by epoch.

For acknowledgements under locks, the form layer needs to distinguish an unchanged response from a
pending DOM patch. **NEEDS SPIKE P5:** if the form cell revision has not advanced on acknowledgement, request the instance snapshot before consuming the candidate. A reply to `gz:sync` reads the already rendered form,
without waiting for a clone to become visible. Do not blindly reset from a stale proxy.

For Ash, call `AshPhoenix.Form.validate(form, params, target: target)` or `AshPhoenix.Form.submit(form, params: params)` in the view. Apply `_add_*`, `_drop_*`, `_sort_*`
only to declared nested forms if using Ash-managed collections. The server owns their identity.

### Uploads, navigation and loading (C §§2.8, 4.2–4.6, 5.3, S §§5, 12.7)

```heex
<form id="cover-upload" phx-change="check-cover" phx-submit="save-cover">
  <.live_file_input upload={@uploads.cover} hidden />
  <Islands.cover id="cover" upload={@uploads.cover} />
</form>
```

```tsx
const cover = useLiveUpload(() => p.upload, {cancelEvent: "cancel-upload"});
<div phx-drop-target={p.upload.ref}>
  <button type="button" onClick={() => cover.showFilePicker()}>Choose cover</button>
  <button type="button" onClick={() => cover.submit()}>Upload</button>
</div>
```

Locate `inputEl()` by current upload ref inside the owning form. Phoenix's `live_file_input/1` sets accept, multiple, tracking attributes and auto-upload (`phoenix_component.ex:3374-3398`).
Do not create another input or append forms to `body`. `showFilePicker()` clicks that input. `addFiles(File[] | DataTransfer)` calls `upload` or `uploadTo` for the configured form target.
`submit()` calls `form.requestSubmit()`. `cancel(ref?)` sends one cancel event per selected ref. The app calls `cancel_upload/3` and consumes finished uploads. `clear()` cancels all and clears
selection. `entries()`, `progress()` (mean, zero if empty) and `valid()` derive from the config. On ref rotation resolve again. Release listeners on disposal. Put the same `:if` around the form
and island so LiveView removes its input. This avoids reliance on private upload attributes.

```tsx
const nav = useLiveNavigation();
<Link patch="/queue?page=2" replace>Next</Link>
<button onClick={() => nav.navigate("/shelves")}>Shelves</button>
```

`Link` consumes routing props, forwards children and ordinary anchor attributes, sets `href` and `data-phx-link="patch"` or `"redirect"`, and `data-phx-link-state="push"` or `"replace"`.
`navigate` wins over `patch`, then `href`, then `#`. Plain `href` reloads. Restrict live targets to same-origin paths and reject unsafe schemes. In HEEx use `<.link>` itself. Use `hook.js()` for
imperative navigation, never private history methods. An unsaved draft can cancel the documented `phx:before-navigate` event with `preventDefault()` on versions providing it (1.2.8+).

Each client-only island imports its implementation on attachment. The outer element keeps
current props during the wait. Ignore import completion for a disposed generation. Inside client-only
islands use `lazy(() => import("./Chart"))` under `Loading`. SSR islands must resolve before the
hydration pass. An `assign_async` result is a prop, not a client fetch. Read `loading`, `failed`
and `result` in JSX. No second async cache for server data.

## 8. Server rendering

Run synchronous SSR only for an HTTP render with a configured adapter and an enabled island. An installed `plug Gizzard.HTTP` marks the request process and clears its own mark in a
`register_before_send` callback. Use a namespaced request token, never process-wide counters or retained assigns. For HTTP, `.Host` renders directly. Controller views cannot turn a stateful
component into ordinary HTML (`phoenix_live_view/engine.ex:18-47`). Outside that scope render the internal LiveComponent. Its socket gives a public `connected?/1` check for disconnected test renders.
Never invoke SSR on connected mount, patches, async completion, navigation, retries or reconnect. A missing HTTP plug must fail `doctor`. **NEEDS SPIKE P1:** confirm request scope and clearing for
nested renders, test connection reuse and error paths. If cleanup cannot be guaranteed, wrap the browser pipeline call in `try/after`. Do not rely on the prototype's private `$phx_transport_pid`.

```elixir
config :gizzard, otp_app: :demo, ssr: true, adapter: Gizzard.SSR.Node
# In the application's children when this adapter is enabled:
{Gizzard.SSR.Node, :demo}
```

The static renderer produces one normalized snapshot. Resolve the stream references from the saved row HTML. Pass the resulting data and exact DOM ID to the adapter. Pass the original snapshot to
HEEx. The root layout places `<Gizzard.SSR.hydration_script nonce={@csp_nonce} />` before the module script. Generate the script from the installed `@solidjs/web` at build or dev server startup.
Use its nonce support. Do not interpolate props into it. Missing script output disables SSR with a setup diagnostic, not an inert marker. Do not let page-specific data enter cached bootstrap bytes.

```ts
import { renderToString } from "@solidjs/web";

const html = renderToString(() => tree(request), {renderId: request.id});
return {html, render_id: request.id, modules: [request.component]};
```

The request is `{component,id,schema,props,slots,commands}` with materialized props. Verify the returned ID, schema against the server registry, and response shape. Include the SSR marker only
on success. A client-only island, or an async read unsupported by `renderToString`, gets no server children. Do not stream partial HTML through HEEx. Load the server registry eagerly, even if the
browser splits imports. Awaited `renderToStream` for component-internal async work is outside this contract (C §2.6). Use `assign_async` for server-owned deferred data.

The Vite adapter posts only to a local development middleware at `/__gizzard/render`. Limit body size, require JSON, disallow cross-origin browser requests and import only the fixed server entry.
Never accept a module path from the request. In production bundle the server with the Node export condition, dependencies included, at `priv/gizzard/server.mjs`. Resolve via the configured OTP app.
Use Node 22.12+ and `nodejs >= 3.1.4` with a tested 3.2 release. Older pools can cross replies between requests (C §6.3). One request owns one render context. Do not share stores across calls.

Apply a one-second total deadline per render including queue wait, and discard a timed-out worker. On unavailable service, timeout, exception, malformed output or missing component, omit HTML and
`ssr`, log the code, module and fix, and continue on the client in both environments. Use `:telemetry.span([:gizzard, :ssr], %{component: name, adapter: adapter}, ...)` with status and native
duration. No props, slots, raw exceptions or tokens. Projection errors are not SSR failures and must not be hidden by fallback. Resolve validated module IDs against the Vite client manifest for
preload links. Emit deduplicated links before affected hosts, never executable head strings.

## 9. Tooling and agent experience

### Installation and builds

Use Igniter to compose `phoenix_vite.install` on a fresh app. Merge existing JSON, formatter and Mix settings. Patch the browser pipeline, root head and existing LiveSocket registration. Do not
replace `app.js`, add a second LiveSocket, overwrite dependencies or install a demo route. Preserve colocated hooks. If a custom JS setup is ambiguous, show the exact missing edit and fail the step.
A second install must make no changes. V §7.5 and L §7.4 explain the cost of silent replacements.

```ts
import { defineConfig } from "vite";
import gizzard from "gizzard/vite";

export default defineConfig({ plugins: [gizzard()] });
```

This shows the Gizzard addition. Retain the Phoenix Vite plugin for watchers and aliases. Gizzard installs `@solidjs/vite-plugin` with `ssr: true` for hydratable DOM and server output. Set TS
`jsx: "preserve"`, `jsxImportSource: "@solidjs/web"`, strict checking, and compatible module resolution. Require and dedupe matching 2.x `solid-js` and `@solidjs/web` peers and one signals
runtime. Use `file:../deps/gizzard` in the standard app. Check Hex and JS versions together.

Use the Phoenix Vite dev tags and production manifest helper. Refresh Tailwind sources on `.ex` and `.heex` changes. Close the watcher on stdin EOF, including the Windows executable path.
Build `mix compile`, Vite client with manifest, then SSR if enabled, then release. Vite alone hashes the module graph. Exclude it from `phx.digest`. Include the server bundle and Node only
for the Node adapter in Fly and Docker runtime images. R §5.12 found two URLs for the same app. A release test counts requests and executions, not files on disk.

Later, allow the same contract to name a public LiveView colocated source. No new `~H` parser.

```heex
<script :type={Phoenix.LiveView.ColocatedJS} name="Badge" key="islands"
        extension="tsx" manifest="gizzard.ts">
  export default function Badge(p: {label: string}) { return <b>{p.label}</b> }
</script>
```

Bind `island :badge, from: {:colocated, "Badge"}` to that manifest. The generated `Check` validates this default export too. Use generated prop types for application code. Resolve under the active Mix environment, map errors to the source file and line,
and reject ambiguous names. **NEEDS SPIKE P7:** Vite and `tsc` over `_build/phoenix-colocated`
with the public manifest (E §2.7, C §4.5). Do not introduce a sigil that writes into `assets`.

### Diagnostics, docs and tests

`doctor` checks Elixir 1.20.5+ within 1.20, OTP 28, LiveView 1.2+ with matching JS, Solid peers, Vite plugin order, TS resolution, manifest freshness, duplicate keys, HTTP plug, hook registration,
bootstrap order and conditional SSR setup. Require matching JS types or report the 1.2.15 packaging fix. Use a pinned 1.2.18 fixture and check the oldest supported 1.2 with its shipped types (C §4.7). Report absent features such as older optional navigation guards.
Check paths and run a dev or built SSR probe when configured. Never report a static source match as evidence of a successful hydration. Machine output uses stable codes and relative locations.

```json
{"code":"GZ101","severity":"error","file":"lib/demo_web/islands.ex","line":4,"component":"DemoWeb.Islands.queue","expected":"assets/islands/Queu.tsx","fix":"Set from: \"islands/Queue.tsx\"."}
```

Native warnings stay native. Library errors name phase, component, path, expected shape, received
type and one actionable fix. Only show non-sensitive literals. `mix gizzard.components --format json`
and `DemoWeb.Islands.__gizzard__()` expose the same facts to shells, IEx and Tidewave. ExDoc groups
functions and publishes Markdown and `llms.txt`. Ship `usage-rules.md` and short sub-rules for
forms, Ash, streams, SSR and testing in Hex. Sync via `mix usage_rules.sync`, never paste stale rules
into `AGENTS.md`. Include Solid 2 setup rules and the dev diagnostics endpoint (C §1.3, E §6).

Use a real example app for every guide. Extract marked fragments from compiling files. CI diffs regenerated pages and runs `mix usage_rules.validate`, doctests, strict `tsc`, negative compiler
fixtures matching §1, and both bundles. Check each runtime export against its declaration. Compile the installed package in a fresh `phx.new` app. Do not test only a path checkout (V §5.14, S §13).

```elixir
import Gizzard.Test

{:ok, view, _} = live(conn, ~p"/queue")
assert island(view, id: "reading").props["books"] == []
emit(view, "reading", :add, %{"book" => %{"title" => "Piranesi"}})
assert_reply view, %{"ok" => true, "body" => %{"reset" => true}}
assert_push_event view, "gz:push:reading", %{"name" => "added"}
assert [%{"title" => "Piranesi"}] = island(view, id: "reading").props["books"]
```

`island/2` parses `render(view)` or HTML, reads companion rows and returns `name`, `id`, `props`, `slots`, `handlers`, `class`, `ssr`, `epoch` and `version`. Reject unknown options with `ArgumentError`.
`emit/4` checks the declaration, constructs the wire value and uses `render_hook/3`. It cannot run JS commands. A browser test covers them. No diff-off test mode and no mock of Solid context.

```ts
await page.goto("/queue");
await page.locator("#reading[gz-ready]").waitFor();
await page.getByLabel("Book title").fill("Piranesi");
await page.getByRole("button", {name: "Add book"}).click();
await expect(page.getByRole("listitem")).toHaveText("Piranesi");
await expect(page.getByRole("status")).toHaveText("Added Piranesi");
```

The runtime sets the plain `gz-ready` attribute after mounting and first flush and removes it on disposal. The button enables
only when bound. For hydration tests tag real nodes before loading the bundle and compare identity,
focus and typed text *after* join. H used this method in Chromium, not all browsers.

## 10. Parity map

Numbers refer to S §10 at `28643db6` plus `35756379`. These are delivery obligations, not passing test counts. A different spelling is not a second supported API.

| Checklist group | Where it lands | Phase |
|---|---|---|
| Component rendering 1–16 | Generated HEEx, spreads, IDs, controllers/layouts, forms, isolation, errors and disposal (§§1–5, 7) | P1–P3 |
| Props and encoding 17–31 | Split snapshots, keyed reconciliation, explicit derives, time, async, flash and removals (§§5–7) | P1–P3 |
| Events 32–42 | Delegated Phoenix events and six hook operations via context, typed events, cleanup (§§3, 5, 7) | P3 |
| Streams 43–58 | Native stream companion, multiple keyed arrays, PubSub, transitions via retained row identity (§§5–7) | P4 |
| Slots 59–65 | UTF-8 HEEx functions, SSR, update and removal, native declaration diagnostics (§5) | P6 |
| Navigation 66–73 | `Link`, Phoenix link attributes and HEEx `<.link>` (§7) | P6 |
| Forms 74–81 | Map, Ecto and Ash form projection, nesting, translation and unloaded fields (§6) | P5 |
| Forms 82–97 | Typed paths, accessible attrs, arrays, validation, reset, provider and reply ordering (§7) | P5 |
| Uploads 98–108 | Config and entry projection, native input, manual/auto, drop, cancel and cleanup (§§6–7) | P6 |
| SSR 109–118 | HTTP only, adapter, bootstrap, per-island fallback, telemetry and takeover (§8) | P1, P4 |
| Tooling 119–129 | Vite, HMR, install, TS, lazy imports, i18n providers, deployment and watchers (§9) | P3, P4, P7 |
| Testing 130–133 | Snapshot reader, selectors, invalid options and actual handlers (§9) | P3, P6 |
| Branch 134–135 | Default changed-cell transport, opt-out and once values (§5) | P2 |
| Branch 136–137 | `on_pick` command template, named slots (§5) | P6 |
| Branch 138–140 | Colocated TSX, generated components and single schema with TS generation (§§2, 9) | P2, P7 |
| Branch 141–143 | Scoped sender and subscription, reply state, transform, cancellation (§§5, 7) | P3, P6 |
| Branch 144–148 | Navigation, connection, shared state, element/socket access, redacted debugging (§§3, 7) | P3, P6 |
| Branch 149–150 | Manifest preload links and `mix gizzard.gen` (§§8–9) | P3, P4 |

Deliberate differences:

- No untyped `<.solid name>` or unchecked free-form assigns. `island :queue, from: "islands/Queue.tsx"`
  registers a callable component. A repeated instance needs a meaningful ID, never a render counter.
- No unlimited or `except:` derive. New fields cannot silently become public. No raw exception payloads.
- No synthetic delete warning for a missing native row. Phoenix performs the no-op without exposing
  the delete to the observer. No special transition package dependency: use Solid 2 row lifecycle.
- No parallel `~SOLID`, `push_action`, `useLiveActions`, submit directive or HEEx wrapper around a
  Solid link. Use colocated TSX, generated pushes, `useLiveEvent`, `onSubmit` and `<.link>` respectively.
- No nested JSON Patch for ordinary data. A changed list sends the list. Use a stream for a growing
  collection. No compatibility mode for Solid 1 or stock esbuild.

## 11. Delivery plan

Each phase ends with an observable check. Run high-risk experiments before building dependent layers. The fixtures below are proposed checks, not runs in the empty library.

| Phase | Unit and dependency | Independent check |
|---|---|---|
| P1 | Transport and lifecycle slice, one hand-written counter and list. **NEEDS SPIKE:** split attribute, request scoping, internal component joins, locked ancestor, computed props and memory. | Run H's node tags with the new host, two roots, controller, nested view, swaps, reconnect, crash and join removal. Run the lock and memory checks below before choosing the retained state. |
| P2 | Contract compiler, core projections, snapshot cells, defaults, once, TS generation and reflection. | Compile E1/E2/E3 fixtures. Mutate a spread, filter a list, delete an optional prop and clear flash. Compare client state with each complete projection. Remove a declaration and fail `--check`. |
| P3 | Core bridge, typed dispatch, Vite install, generator, doctor and test reader. | Install twice in a fresh app and a customized one. Build and exercise a typed counter in a real browser. Reject forged payloads, check replies and scope, then throw and suspend one sibling while another updates. |
| P4 | Native stream and optional SSR. **NEEDS SPIKE:** current stream DOM under lock, SSR seed, runtime selection and release packaging. | Compare visible native rows with Solid after every stream operation and rejoin. Test SSR on/off, disabled JS, missing bootstrap, timeout, wrong ID and worker isolation. Run a release with no `node_modules` directory. |
| P5 | Form sessions, Ecto and Ash. **NEEDS SPIKE:** repeat E6/E7 on Ash 3.42.1 and ash_phoenix 2.3.27 before fixing the projection. | Run §1. Delay validation beyond debounce, type again, normalize on save, reject, reset and reorder nested records. Test forbidden embeds, calculations, page tokens and authorized PubSub refetch on every outbound path. |
| P6 | Slots, JS templates, shared context, navigation, reply helpers and upload controller. | Change a handler target, test UTF-8 and slot removal, navigate with a sticky root, cancel an upload, rotate its ref and remove the form. Exercise two simultaneous inputs, manual and auto-upload. |
| P7 | Colocation and release fixtures. **NEEDS SPIKE:** compile public `ColocatedJS` TSX through the installed Vite plugin. | Delete `_build`, regenerate, type-check, edit and remove a colocated component. Run a hashed lazy import on the release. Check one app execution, CSS refresh, packaged docs and Windows watcher shutdown. |

For the P1 lock experiment use the recipe in L Appendix A in a browser with real LiveView 1.2. Delay acknowledgement of a surrounding `phx-change` after the first event. Apply two independent
changes, including different keys, while locked. Record transport frames and visible DOM separately.

```ts
await expect(page.locator("#letters li")).toHaveText(["a", "b", "c", "d", "e"]);
await expect(page.locator("#letters output")).toHaveText("5");
```

Repeat with a push from the island itself, a dropped callback, reversed snapshot delivery and a rejoin. Compare the actual changed dynamic bytes against full snapshots. A final DOM assertion
alone cannot prove that an unchanged list stayed off the wire. Replay V #160 with `books={Enum.filter(@books, & &1.visible)}` and a changed source that leaves the result unchanged.

For memory, hold 100 live sessions with 1,000 rows each. Compare identical pages with native HEEx, full snapshots, retained encoded cells and the native stream companion. After GC measure process
heaps and off-heap binary retention, not just terms. Remove all hosts and measure again. Record bytes per session, server CPU, actual socket bytes and browser parse time. If retained values
break the app's session budget, compare per-cell digests and a parent re-render on resync before freezing P2. Do not claim a savings from attribute sizes or a maintainer estimate (V §5.2).

For P4 run the same compiled Solid 2 tree in a Node pool and a pooled QuickBEAM context. Compare HTML, hydration identity, concurrent request isolation, timeout recovery, RSS and latency including
queueing. Try a production bundle beside LazyHTML. A failure in QuickBEAM leaves Node as the only shipped production adapter. Test a throwing server component without interrupting siblings.

## Rationale

The evidence establishes individual mechanisms. It does not prove their composition in Gizzard.

| Decision | Evidence and rejected alternative |
|---|---|
| Declare in Elixir, implement in TSX | E1 verified emitted `attr` warnings. E2 verified guarded plain calls. E3 disproved general HEEx inference. TS-first declarations cannot express safe server projections or Ash visibility without another schema. A sigil that forwards all assigns leaked tokens in L §3.2. |
| Bind handlers explicitly | E §2.4 documents halt-with-reply hooks. A catchall `handle_event/3` does not prove any event is handled. A named function is checkable without a tracer or private HEEx parser. **NEEDS SPIKE:** exact diagnostics and dependency invalidation on 1.20.5. |
| Use native HTML dynamics as the diff | C §3.1 measured equal keyed DOM work for whole values and leaf patches. R §7.1 ran the computed-prop failure. L §5.3 lost a delta under a lock. Keeping the attribute readable removes an application patch log and test replay. **NEEDS SPIKE:** multi-part delivery and memory in P1. |
| Keep an internal instance | E §§2.2–2.3 describe the lifecycle. Function components alone cannot remember emitted cells. Process-dictionary counters broke identity in L §5.6. A per-instance GenServer adds failure and cleanup paths without owning any new state. |
| Require positive HTTP scope | H used a private transport key. A Plug distinguishes controller HTML from a connected view without `socket={@socket}`. **NEEDS SPIKE:** process lifetime in P1. No user data in the mark. |
| Self-starting element and borrowed hook | H verified DOM identity through hydration and join in Chromium. Hook-only startup lost focus in a second root. A one-time scan leaked a removed root. No private reset of `_$HY.done`. **NEEDS SPIKE:** dynamic imports, sticky and production cross-browser cases. |
| Per-root isolation and keyed stores | C §§2.2–2.5 ran wrong-key, shared scheduler and disposal probes. A signal per prop rebuilds rows. One portal root cannot SSR. Shared values have a narrower lifetime than module globals. **NEEDS SPIKE:** shared cleanup and temporary optimistic IDs. |
| Native stream rows and upload input | C §§4.2, 4.6 and E §2.6 describe the alternatives. Reimplementing five-element insert tuples and private upload attributes couples releases. Hidden DOM costs client memory and a scan. **NEEDS SPIKE:** stream locks, SSR extraction and upload ref rotation. |
| Trusted slot strings | S §12.7 and L §5.5 expose wrapper and replacement costs. LiveView cannot own descendants of an ignored host. A portal would need a target before hydration. Hold that alternative until it preserves SSR, focus and hook ownership. |
| One allow-list and explicit forms | E6/E7 found actor and forbidden-field paths. L §7.1 sent a password hash. Separate JSON derives or raw event payloads bypass policy. S §12.4 and L §5.10 reproduced lost errors and stale replies. **NEEDS SPIKE:** current Ash semantics and locked submit acknowledgement. |
| Vite and optional Node SSR | C §§5–6 document compiler and runtime requirements. R §5.12 observed duplicate imports. L §5.4 reproduced fatal production exceptions. Embedded rendering remains unproven for Solid 2. No unconditional Node runtime or per-island process boot. |
| Ship integration checks with the API | V §5.14 found eight stale agent instructions. S §13 showed mocked hooks passing while the browser failed. CI builds the installed example and compiles the snippets instead of trusting copied signatures. |

The implementation reference for the fixed hydration decision is `gizzard-proto/hydration` at `f192cf5`, `lib/proto.ex` and `assets/app.jsx`. Keep its observable invariant, not its global
root map, private process key or per-render Node launch:

```ts
expect(await original.evaluate(node => node.isConnected)).toBe(true);
expect(await page.locator("#reading section").count()).toBe(1);
```
