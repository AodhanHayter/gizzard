defmodule Gizzard.EventsTest do
  # `event` and `push`: what the compiler prints for each mistake, and what the generated `push_<island>` and
  # `reply_<island>` send or refuse. The compiler's own texts are those of Elixir 1.20.5 and LiveView 1.2.18.
  #
  # These mistakes are silent when the code compiles. Each is listed here and in docs/design/phase-3-notes.md:
  #
  #   * an extra key in a payload or a reply, because map patterns are open: it raises when it runs
  #   * a payload whose type the checker does not know, such as `socket.assigns.count` or event params: it raises
  #     when it runs
  #   * a wrong value inside a list, or inside a `{Module, fields}` struct: the checker sees only the list or the
  #     struct, and the encoder refuses the value when it runs
  #   * a push to a DOM id that no island on the page has: nothing receives it, and nothing says so
  #   * `{:noreply, socket}` from the handler of an event that declares a reply: the promise resolves with no
  #     reply
  #   * an `on_<name>` that names an event no `handle_event/3` handles: the LiveView crashes, as with `phx-click`
  #   * a missing `on_<name>` when the call has a spread, `{@props}`
  use ExUnit.Case, async: false

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Compile
  alias Phoenix.LiveView.JS

  @endpoint Gizzard.TestApp.Endpoint

  @islands """
  defmodule NS.Islands do
    use Gizzard

    event :remove, %{id: :string}
    event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
    push :highlight, %{id: :string}
    push :rename, %{id: :string, item: %{name: :string, qty: :integer}}
    solid :cart
  end
  """

  # A LiveView that sends what `render_hook` names, and keeps the message of what was refused.
  @live """
  defmodule NS.Line do
    defstruct [:name, :qty, :token]
  end

  defmodule NS.Page do
    use Phoenix.LiveView
    import NS.Islands

    def mount(_params, _session, socket), do: {:ok, assign(socket, error: nil)}

    def handle_event("reply", %{"case" => name}, socket) do
      reply_cart(socket, :set_qty, apply(__MODULE__, :value, [name]))
    end

    def handle_event("push", %{"case" => name}, socket) do
      {:noreply, push_cart(socket, "cart", :rename, apply(__MODULE__, :value, [name]))}
    rescue
      error in Gizzard.EncodeError -> {:noreply, assign(socket, error: Exception.message(error))}
    end

    def value("qty"), do: %{qty: 3}
    def value("rename"), do: %{id: "a", item: %{name: "Tea", qty: 2}}
    def value("extra"), do: %{id: "a", item: %{name: "Tea", qty: 2, token: "SECRET"}}
    def value("struct"), do: %{id: "a", item: struct!(NS.Line, name: "Tea", qty: 2, token: "SECRET")}

    def render(assigns) do
      ~H\"\"\"
      <p id="error">{@error}</p>
      <.cart on_remove="remove" on_set_qty="set_qty" />
      \"\"\"
    end
  end
  """

  # An island module that declares `body`, with a `Cart.tsx` beside it.
  defp declare(body) do
    source = """
    defmodule NS.Islands do
      use Gizzard

      #{body}
    end
    """

    Compile.compile([{"assets/solid/Cart.tsx", ""}, {"lib/islands.ex", source}])
  end

  # A LiveView module with `body`, compiled beside the islands above.
  defp caller(body) do
    source = """
    defmodule NS.Page do
      use Phoenix.LiveView
      import NS.Islands

    #{body}
    end
    """

    Compile.compile([
      {"assets/solid/Cart.tsx", ""},
      {"lib/islands.ex", @islands},
      {"lib/page.ex", source}
    ])
  end

  defp compiled do
    Compile.load!([
      {"assets/solid/Cart.tsx", ""},
      {"lib/islands.ex", String.replace(@islands, "NS.Islands", "NS.Islands")},
      {"lib/page.ex", @live}
    ])
  end

  @expected """
      but expected one of:

          #1
          term(), binary(), :highlight, %{..., id: binary()}

          #2
          term(), binary(), :rename, %{..., id: binary(), item: %{..., name: binary(), qty: integer()}}
  """

  describe "at a call site, the compiler warns" do
    test "of an event that is not wired" do
      warning =
        caller("""
          def render(assigns) do
            ~H\"\"\"
            <.cart on_set_qty="set_qty" />
            \"\"\"
          end
        """)

      assert warning == """
             warning: missing required attribute "on_remove" for component NS.Islands.cart/1
                 │
               7 │     <.cart on_set_qty="set_qty" />
                 │     ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "of a push payload of the wrong type, written out" do
      assert caller(~s|  def go(socket), do: push_cart(socket, "cart", :highlight, %{id: 1})|) ==
               """
               warning: incompatible types given to NS.Islands.push_cart/4:

                       NS.Islands.push_cart(socket, "cart", :highlight, %{id: 1})

                   given types:

                       dynamic(), binary(), :highlight, -%{id: integer()}-

               #{@expected}
                   where "socket" was given the type:

                       # type: dynamic()
                       # from: lib/page.ex:5:10
                       _ = socket

                   type warning found at:
                   │
                 5 │   def go(socket), do: push_cart(socket, "cart", :highlight, %{id: 1})
                   │                       ~
                   │
                   └─ lib/page.ex:5:23: NS.Page.go/1\
               """
    end

    test "of a push payload of the wrong type, from a variable" do
      warning =
        caller("""
          def go(socket) do
            id = 1
            push_cart(socket, "cart", :highlight, %{id: id})
          end
        """)

      assert warning == """
             warning: incompatible types given to NS.Islands.push_cart/4:

                     NS.Islands.push_cart(socket, "cart", :highlight, %{id: id})

                 given types:

                     dynamic(), binary(), :highlight, -%{id: integer()}-

             #{@expected}
                 where "id" was given the type:

                     # type: integer()
                     # from: lib/page.ex:6:8
                     id = 1

                 where "socket" was given the type:

                     # type: dynamic()
                     # from: lib/page.ex:5:10
                     _ = socket

                 type warning found at:
                 │
               7 │     push_cart(socket, "cart", :highlight, %{id: id})
                 │     ~
                 │
                 └─ lib/page.ex:7:5: NS.Page.go/1\
             """
    end

    test "of an unknown push name" do
      assert caller(~s|  def go(socket), do: push_cart(socket, "cart", :highlihgt, %{id: "a"})|) ==
               """
               warning: incompatible types given to NS.Islands.push_cart/4:

                       NS.Islands.push_cart(socket, "cart", :highlihgt, %{id: "a"})

                   given types:

                       dynamic(), binary(), -:highlihgt-, %{id: binary()}

               #{@expected}
                   where "socket" was given the type:

                       # type: dynamic()
                       # from: lib/page.ex:5:10
                       _ = socket

                   type warning found at:
                   │
                 5 │   def go(socket), do: push_cart(socket, "cart", :highlihgt, %{id: "a"})
                   │                       ~
                   │
                   └─ lib/page.ex:5:23: NS.Page.go/1\
               """
    end

    # The checker must keep the payload of one push apart from that of another, and look inside it.
    test "of a push payload that fits another push" do
      for payload <- [
            ~s|%{id: "a"}|,
            ~s|%{id: "a", item: %{name: 1, qty: 2}}|,
            ~s|%{id: "a", item: 1}|
          ] do
        warning = caller("  def go(socket), do: push_cart(socket, \"cart\", :rename, #{payload})")

        assert warning =~ "incompatible types given to NS.Islands.push_cart/4"
        assert warning =~ @expected
      end

      assert caller("""
               def go(socket) do
                 push_cart(socket, "cart", :rename, %{id: "a", item: %{name: "Tea", qty: 2}})
               end
             """) == ""
    end

    test "of a push to an id that is not a string" do
      warning = caller(~s|  def go(socket), do: push_cart(socket, 1, :highlight, %{id: "a"})|)

      assert warning =~ "dynamic(), -integer()-, :highlight, %{id: binary()}"
      assert warning =~ @expected
    end

    test "of a reply of the wrong type" do
      assert caller(~s|  def go(socket), do: reply_cart(socket, :set_qty, %{qty: "2"})|) == """
             warning: incompatible types given to NS.Islands.reply_cart/3:

                     NS.Islands.reply_cart(socket, :set_qty, %{qty: "2"})

                 given types:

                     dynamic(), :set_qty, -%{qty: binary()}-

                 but expected one of:

                     term(), :set_qty, %{..., qty: integer()}

                 where "socket" was given the type:

                     # type: dynamic()
                     # from: lib/page.ex:5:10
                     _ = socket

                 type warning found at:
                 │
               5 │   def go(socket), do: reply_cart(socket, :set_qty, %{qty: "2"})
                 │                       ~
                 │
                 └─ lib/page.ex:5:23: NS.Page.go/1\
             """
    end

    test "of a reply to an event that has none" do
      warning = caller(~s|  def go(socket), do: reply_cart(socket, :remove, %{})|)

      assert warning =~ "dynamic(), -:remove-, -empty_map()-"
      assert warning =~ "term(), :set_qty, %{..., qty: integer()}"
    end

    test "and not of the mistakes that only show when the code runs" do
      silent = """
        def go(socket, params) do
          socket
          |> push_cart("cart", :highlight, %{id: "a", extra: 1})
          |> push_cart("cart", :highlight, %{id: params["id"]})
          |> push_cart("nowhere", :highlight, %{id: "a"})
        end
      """

      assert caller(silent) == ""
    end
  end

  # The message of the compile error that a declaration stops on, without the stack.
  defp stopped(body) do
    [message, _stack] =
      body
      |> declare()
      |> String.replace_prefix(
        "== Compilation error in file lib/islands.ex ==\n** (CompileError) ",
        ""
      )
      |> String.split("\n    lib/islands.ex:", parts: 2)

    message
  end

  describe "in a declaration" do
    test "GZ111: a payload or a reply that is not a shape" do
      assert stopped("push :highlight, [:id]\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ111: push :highlight has [:id] where a shape is expected: a map of field names to types. Write,
             for example:

                 push :highlight, %{id: :string}\
             """

      assert stopped("event :pick, %{id: :string}, reply: :ok\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ111: the reply of event :pick has :ok where a shape is expected: a map of field names to types. Write,
             for example:

                 event :pick, %{id: :string}, reply: %{id: :string}\
             """
    end

    test "GZ102: what only a whole prop can be, inside a payload" do
      assert stopped("event :pick, %{photo: :upload}\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ102: event :pick has type %{photo: :upload}, in which :upload cannot be part of a payload. Forms,
             streams, uploads and JS commands are props of their own: declare each with attr.\
             """
    end

    test "GZ102: a type in a payload that is not a type" do
      assert stopped("event :pick, %{id: :strin}\n  solid :cart") =~
               "lib/islands.ex:4: gizzard GZ102: event :pick has type %{id: :strin}, " <>
                 "in which :strin is not a type."
    end

    test "GZ102: a JS command inside a value" do
      assert stopped("attr :menu, %{open: Phoenix.LiveView.JS}\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ102: attr :menu has type %{open: Phoenix.LiveView.JS}, which holds a JS command inside a value. A command
             becomes a function in the browser, so it is a prop of its own. Declare it with:

                 attr :menu_command, Phoenix.LiveView.JS\
             """
    end

    test "GZ103: a struct in a payload names no fields" do
      assert stopped("push :x, %{user: Gizzard.TestApp.Org}\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ103: push :x has type %{user: Gizzard.TestApp.Org}, which does not say which fields may be sent to the
             browser. List them:

                 push :x, %{user: {Gizzard.TestApp.Org, [:id, :name]}}

             Only Ash resources can be used bare, because they mark their public attributes.\
             """
    end

    test "GZ104: a field list in a reply names a field that does not exist" do
      declaration = "event :x, %{}, reply: %{org: {Gizzard.TestApp.Org, [:nope]}}\n  solid :cart"

      assert stopped(declaration) ==
               "lib/islands.ex:4: gizzard GZ104: the reply of event :x: Gizzard.TestApp.Org has no " <>
                 "field :nope. Name one of :id, :name, :billing_key, :members."
    end

    test "GZ105: a name that cannot be an event or a push" do
      assert stopped("event :addItem, %{}\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ105: event :addItem: the name of an event is an atom with lowercase letters, digits and underscores
             only. It is part of an attribute name, which the browser lowercases. Write, for example:

                 event :add_item, ...\
             """

      assert stopped(~s|push "x", %{}\n  solid :cart|) ==
               ~s|lib/islands.ex:4: gizzard GZ105: push "x": the name of a push is an atom, as in | <>
                 "push :highlight, %{id: :string}"
    end

    test "GZ109: a name declared twice" do
      assert stopped("push :x, %{}\n  push :x, %{}\n  solid :cart") ==
               "lib/islands.ex:5: gizzard GZ109: push :x is declared twice for one island. " <>
                 "Give one of them another name."

      assert stopped("event :x, %{}\n  event :x, %{}\n  solid :cart") ==
               "lib/islands.ex:5: gizzard GZ109: event :x is declared twice for one island. " <>
                 "Give one of them another name."
    end

    test "GZ109: a function that has the name of a generated one" do
      declaration =
        "def push_cart(socket, _id, _name, _payload), do: socket\n  push :x, %{}\n  solid :cart"

      assert stopped(declaration) == """
             lib/islands.ex:6: gizzard GZ109: solid :cart defines push_cart/4, which is already defined in
             NS.Islands. Give your function another name.\
             """
    end

    test "GZ110: an option that event does not take" do
      assert stopped("event :x, %{}, replies: %{}\n  solid :cart") == """
             lib/islands.ex:4: gizzard GZ110: event :x has an option :replies. It takes reply: and required:, as in
             event :x, %{id: :string}, reply: %{ok: :boolean}, required: false\
             """
    end
  end

  defp socket, do: %Phoenix.LiveView.Socket{}

  # Called through `apply`, so that the compiler does not warn of what this test does on purpose.
  defp refused(function, arguments) do
    module = Module.concat(compiled(), Islands)
    error = assert_raise EncodeError, fn -> apply(module, function, arguments) end

    error
    |> Exception.message()
    |> String.replace(~r"tmp/compiled/\w+/", "")
    |> String.replace(~r"GizzardCompiled\d+", "NS")
  end

  describe "when it runs" do
    setup do
      %{page: Module.concat(compiled(), Page)}
    end

    test "push_<island> sends the declared fields to the one island", %{page: page} do
      {:ok, view, _html} = live_isolated(build_conn(), page)

      render_click(view, "push", %{"case" => "rename"})

      assert_push_event(view, "gz:cart", %{
        name: "rename",
        payload: %{"id" => "a", "item" => %{"name" => "Tea", "qty" => 2}}
      })
    end

    test "reply_<island> replies with the declared fields", %{page: page} do
      {:ok, view, _html} = live_isolated(build_conn(), page)

      render_hook(view, "reply", %{"case" => "qty"})

      assert_reply(view, %{"qty" => 3})
    end

    test "a refused push sends nothing", %{page: page} do
      {:ok, view, _html} = live_isolated(build_conn(), page)

      for name <- ["extra", "struct"] do
        html = render_click(view, "push", %{"case" => name})

        assert html =~ "GZ301"
        refute html =~ "SECRET"
        refute_push_event(view, "gz:cart", %{}, 50)
      end
    end

    test "a key that the shape does not name" do
      payload = %{id: "a", item: %{name: "Tea", qty: 2, token: "SECRET"}}

      assert refused(:push_cart, [socket(), "cart", :rename, payload]) == """
             gizzard GZ301: push_cart(socket, "cart", :rename, payload) cannot send its payload.

               at:       payload.item
               expected: only the keys :name, :qty
               got:      a map that also has the key :token

             Add the key to the shape, or leave it out, for example with Map.take(value, [:name, :qty]).

             The type is declared at lib/islands.ex:7.
             """

      assert refused(:reply_cart, [socket(), :set_qty, %{:qty => 1, "token" => "SECRET"}]) == """
             gizzard GZ301: reply_cart(socket, :set_qty, payload) cannot send its payload.

               at:       payload
               expected: only the keys :qty
               got:      a map that also has the key "token", a string

             Add the key to the shape, or leave it out, for example with Map.take(value, [:qty]).

             The type is declared at lib/islands.ex:5.
             """
    end

    test "a struct where a shape is declared, even one with the declared keys" do
      line = %{__struct__: URI, name: "Tea", qty: 2, token: "SECRET"}

      assert refused(:push_cart, [socket(), "cart", :rename, %{id: "a", item: line}]) == """
             gizzard GZ301: push_cart(socket, "cart", :rename, payload) cannot send its payload.

               at:       payload.item
               expected: a map with the keys :name, :qty
               got:      a %URI{} struct

             Pass the declared keys only, for example Map.take(value, [:name, :qty]), or declare {URI, [:name, :qty]} in place of the shape.

             The type is declared at lib/islands.ex:7.
             """

      assert refused(:reply_cart, [socket(), :set_qty, %{__struct__: URI, qty: 1}]) =~
               "got:      a %URI{} struct"
    end

    test "a wrong type, a missing key, and a struct without the declared keys" do
      for {payload, at, got} <- [
            {%{qty: "2"}, "payload.qty", "a string of 1 byte"},
            {%{}, "payload.qty", "no :qty key"},
            {%URI{}, "payload", "a %URI{} struct"},
            {nil, "payload", "nil"}
          ] do
        message = refused(:reply_cart, [socket(), :set_qty, payload])

        assert message =~ "reply_cart(socket, :set_qty, payload) cannot send its payload."
        assert message =~ "at:       #{at}\n"
        assert message =~ "got:      #{got}\n"
      end
    end

    test "a wrong value where the checker cannot look" do
      module =
        Compile.load!([
          {"assets/solid/Cart.tsx", ""},
          {"lib/islands.ex",
           """
           defmodule NS do
             use Gizzard

             push :tags, %{tags: {:list, :string}}
             solid :cart
           end
           """}
        ])

      error =
        assert_raise EncodeError, fn ->
          module.push_cart(socket(), "cart", :tags, %{tags: ["a", 1]})
        end

      assert Exception.message(error) =~ """
               at:       payload.tags[1]
               expected: :string
               got:      1
             """
    end

    test "a struct inside an untyped value" do
      module =
        Compile.load!([
          {"assets/solid/Cart.tsx", ""},
          {"lib/islands.ex",
           """
           defmodule NS do
             use Gizzard

             push :data, %{data: :map}
             solid :cart
           end
           """}
        ])

      error =
        assert_raise EncodeError, fn ->
          module.push_cart(socket(), "cart", :data, %{data: %{owner: %URI{host: "SECRET"}}})
        end

      message = Exception.message(error)

      assert message =~ """
               at:  payload.data.owner
               got: a %URI{} struct inside a value typed :map

             Structs cross to the browser only when the declaration names their fields:

                 push :data, %{data: %{owner: {URI, [:id, :name]}}}
             """

      refute message =~ "SECRET"
    end

    test "an on_ attribute that is not the name of an event" do
      module = Module.concat(compiled(), Islands)
      command = JS.push("remove", value: %{token: "SECRET"})

      error =
        assert_raise EncodeError, fn ->
          render_component(Function.capture(module, :cart, 1),
            on_remove: command,
            on_set_qty: "set_qty"
          )
        end

      assert error |> Exception.message() |> String.replace(~r"tmp/compiled/\w+/", "") == """
             gizzard GZ301: <.cart id="cart"> cannot send prop `on_remove`.

               at:       on_remove
               expected: :string
               got:      a %Phoenix.LiveView.JS{} struct

             The type is declared at lib/islands.ex:4.
             """
    end

    test "a JS command is sent as its operations, and a struct in an argument is refused" do
      module =
        Compile.load!([
          {"assets/solid/Menu.tsx", ""},
          {"lib/islands.ex",
           """
           defmodule NS do
             use Gizzard

             attr :close, Phoenix.LiveView.JS, required: true
             attr :open, Phoenix.LiveView.JS
             solid :menu
           end
           """}
        ])

      close = JS.add_class("closed", to: {:closest, ".menu"})
      html = render_component(Function.capture(module, :menu, 1), close: close)

      [{"solid-island", attributes, _children}] =
        html |> LazyHTML.from_fragment() |> LazyHTML.to_tree()

      attributes = Map.new(attributes)

      assert JSON.decode!(attributes["data-j-close"]) == [
               ["add_class", %{"names" => ["closed"], "to" => %{"closest" => ".menu"}}]
             ]

      assert attributes["data-j-open"] == "null"
      refute Map.has_key?(attributes, "data-p-close")

      command = JS.push("close", value: %{user: %URI{host: "SECRET"}})

      error =
        assert_raise EncodeError, fn ->
          render_component(Function.capture(module, :menu, 1), close: command)
        end

      assert Exception.message(error) =~ "a %URI{} struct inside a value typed :any"
      refute Exception.message(error) =~ "SECRET"
    end

    test "the host carries each event's name, and phx-target and its copy" do
      module = Module.concat(compiled(), Islands)

      html =
        render_component(Function.capture(module, :cart, 1),
          "phx-target": "#form",
          on_remove: "remove_item",
          on_set_qty: "set_qty"
        )

      [{"solid-island", attributes, _children}] =
        html |> LazyHTML.from_fragment() |> LazyHTML.to_tree()

      assert %{
               "data-e-remove" => "remove_item",
               "data-e-set_qty" => "set_qty",
               "phx-target" => "#form",
               "data-target" => "#form"
             } = Map.new(attributes)
    end
  end
end
