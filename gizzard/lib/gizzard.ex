defmodule Gizzard do
  @moduledoc """
  Declares SolidJS islands as Phoenix function components.

      defmodule MyAppWeb.Islands do
        use Gizzard

        @doc "The shopping cart. Renders assets/solid/Cart.tsx."
        attr :items, {:list, {MyApp.Shop.LineItem, [:id, :name, :qty]}}, required: true
        attr :currency, :string, values: ~w(USD CAD), default: "USD"
        solid :cart
      end

  `event` and `push` declare what the island and the server say to each other. `attr` and `slot` are LiveView's, and `attr` also takes the types of `t:Gizzard.Type.t/0`. The attributes
  declared before `solid` become the island's props; the ones before an ordinary `def` stay that component's
  own. A call site gets LiveView's own compile-time checks: a misspelt, missing or mistyped attribute warns.

  `solid :cart` defines `cart/1`, which renders the host element of the component in `assets/solid/Cart.tsx`
  with one `data-p-<prop>` attribute per prop, so that LiveView resends only the props that changed. Besides
  the declared props it takes `id` (the island's name by default), `class` and `ssr`.

  ## Forms and uploads

  An attribute of type `{:form, shape}` takes a `%Phoenix.HTML.Form{}`, and one of type `:upload` takes
  `@uploads.name`; both are `required: true`. The island then gets a `<form>` of LiveView's own beside it, with
  the call's `phx-change`, `phx-submit` and `phx-target`, and a `live_file_input` for each upload. The component
  renders the controls with `createForm` and `createUpload`, which join them to that form.

  ## Streams and slots

  An attribute of type `{:stream, t}` takes `@streams.name`. Its rows are rendered into a hidden stream
  container before the host, so every `stream/4` operation is LiveView's own, and the component receives the
  rows as a list, each with its DOM id in `__dom_id`.

  A `slot` is HEEx that LiveView renders and keeps patching inside the island, through `<.portal>`. The default
  slot arrives as `props.children` and a named slot as `props.<name>`: one element that the component places
  where it likes, once. A slot of an island takes no attributes, and gives no value to a `:let`: the compiler does
  not warn about one, a variable in it is `nil`, and a pattern raises when the page renders.

  The rows of a stream and the slots are rendered beside the island. Put one element around such an island when it is
  a row of a native stream. DOM ids that start with `gz:` are Gizzard's own.

  An attribute with neither `required: true` nor a `default:` may be left out, and arrives as `null`.

  ## Where the files are

  Components, and the `gizzard.gen.ts` that `mix compile.gizzard` writes for them, are in the nearest
  `assets/solid/` directory at or above the declaring module's file, up to the project's own, which for a
  Phoenix application is `assets/solid/`. There is no option for the path. `solid :order_form` renders
  `OrderForm.tsx` there, and `from:` names another file relative to it.

  An island in `test/support/` needs a `test/support/assets/solid/`. Only the test environment compiles it, so in
  `assets/solid/` it would make `gizzard.gen.ts` stale in one environment or another.
  """

  @doc false
  defmacro __using__(_opts) do
    quote do
      use Phoenix.Component
      import Phoenix.Component, except: [attr: 2, attr: 3, slot: 1, slot: 2, slot: 3]

      import Gizzard,
        only: [
          attr: 2,
          attr: 3,
          slot: 1,
          slot: 2,
          slot: 3,
          event: 2,
          event: 3,
          push: 2,
          solid: 1,
          solid: 2
        ]

      Gizzard.Declaration.__setup__(__MODULE__)
      @on_definition Gizzard.Declaration
      @before_compile Gizzard.Declaration
    end
  end

  @doc """
  `Phoenix.Component.attr/3` with the types of `t:Gizzard.Type.t/0`, and `key:`, the field that identifies a
  row of a list (`:id` by default).
  """
  defmacro attr(name, type, opts \\ []) do
    # A module named in a type is checked while this module compiles, so it is a compile-time dependency and
    # its aliases are not expanded away from one, as LiveView's own `attr` does.
    quote bind_quoted: [name: name, type: type, opts: opts] do
      {type, opts} = Gizzard.Declaration.__attr__(__ENV__, name, type, opts)
      Phoenix.Component.attr(name, type, opts)
    end
  end

  @doc """
  Declares an event that the island sends to the server. `shape` is its payload, a map of field names to types.

  The island gets the attribute `on_<name>`, whose value is the name of a LiveView event, as `phx-click`'s is,
  and a prop of the same name, a function that pushes that event and returns a promise. A call site that does
  not wire it warns when it compiles.

    * `reply: shape` - the shape of the reply. It also adds a clause to `reply_<island>/3`, which returns
      `{:reply, encoded, socket}` for `handle_event/3`.
    * `required: false` - the call site may leave the event out, and the island then has no such function.

  The payload arrives in `handle_event/3` as the browser sent it, with string keys. Nothing checks or casts it
  against the shape: treat it as untrusted input, as any LiveView event's parameters.
  """
  defmacro event(name, shape, opts \\ []) do
    quote bind_quoted: [name: name, shape: shape, opts: opts] do
      attr_opts = Gizzard.Declaration.__event__(__ENV__, name, shape, opts)
      Phoenix.Component.attr(:"on_#{name}", :string, attr_opts)
    end
  end

  @doc """
  Declares a push from the server to one island, with the shape of its payload.

  It adds a clause to `push_<island>(socket, id, name, payload)`, which sends the payload to the island whose
  host has the DOM id `id` and returns the socket. The component receives it with `useServerEvent`.
  """
  defmacro push(name, shape) do
    quote bind_quoted: [name: name, shape: shape] do
      Gizzard.Declaration.__push__(__ENV__, name, shape)
    end
  end

  @doc """
  `Phoenix.Component.slot/3`. An island's slot takes no attributes: `solid` refuses a slot that declares them.
  It gives no value to a `:let` at the call, which the compiler cannot see: a variable is `nil`, and a pattern raises
  when the page renders.
  """
  defmacro slot(name, opts \\ []) do
    {block, opts} = Keyword.pop(opts, :do)
    declare_slot(name, opts, block)
  end

  @doc false
  defmacro slot(name, opts, do: block), do: declare_slot(name, opts, block)

  @doc """
  Defines the island from the attributes, events and pushes declared so far. Besides `<name>/1` it defines
  `push_<name>/4` if a push is declared, and `reply_<name>/3` if an event has a reply.

    * `from:` - the component's file under `assets/solid/`. The default is the island's name in camel case:
      `:order_form` renders `OrderForm.tsx`.
    * `ssr: false` - do not render this island on the server.
  """
  defmacro solid(name, opts \\ []) do
    quote bind_quoted: [name: name, opts: opts] do
      island = Gizzard.Declaration.__solid__(__ENV__, name, opts)

      Phoenix.Component.attr(:id, :string,
        default: Atom.to_string(name),
        doc: "The DOM id of the host element."
      )

      Phoenix.Component.attr(:class, :string, default: nil)

      Phoenix.Component.attr(:"phx-target", :any,
        default: nil,
        doc: "Where the island's events go, as on any element: `{@myself}` in a LiveComponent."
      )

      Phoenix.Component.attr(:ssr, :boolean,
        default: island.ssr,
        doc: "`false` leaves server rendering out."
      )

      if Gizzard.Island.form?(island) do
        Phoenix.Component.attr(:"phx-change", :any,
          required: true,
          doc: "The event of each change of the form, as on `<.form>`."
        )

        Phoenix.Component.attr(:"phx-submit", :any,
          required: true,
          doc: "The event of a submit, as on `<.form>`."
        )
      end

      def unquote(name)(assigns)

      # Kernel's `def`: LiveView's would add a struct pattern to the head, and a wrong value must reach the
      # encoder, which says what is wrong.
      Kernel.def unquote(name)(var!(assigns)) do
        unquote(Gizzard.Template.body(island))
      end

      for clause <- Gizzard.Clauses.define(island), do: Code.eval_quoted(clause, [], __ENV__)
    end
  end

  defp declare_slot(name, opts, nil) do
    quote do
      Gizzard.Declaration.__slot__(__ENV__, unquote(name), unquote(opts))
      Phoenix.Component.slot(unquote(name), unquote(opts))
    end
  end

  defp declare_slot(name, opts, block) do
    quote do
      Phoenix.Component.slot unquote(name), unquote(opts) do
        Module.put_attribute(__MODULE__, :gizzard_in_slot, [])
        unquote(block)
        attrs = Module.delete_attribute(__MODULE__, :gizzard_in_slot)
        Gizzard.Declaration.__slot__(__ENV__, unquote(name), unquote(opts), attrs)
      end
    end
  end
end
