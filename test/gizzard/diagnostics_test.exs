defmodule Gizzard.DiagnosticsTest do
  # Each mistake a declaration or a call site can make, and exactly what the compiler prints for it. The texts
  # are those of Elixir 1.20.5 and LiveView 1.2.18; an upgrade of either may change the native ones.
  use ExUnit.Case, async: false

  alias Gizzard.TestApp.Compile

  @islands """
  defmodule NS.Islands do
    use Gizzard

    attr :items, {:list, %{name: :string}}, required: true
    attr :currency, :string, values: ~w(EUR USD), default: "EUR"
    solid :cart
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

  # A page that calls the islands above with `call`.
  defp call(call) do
    page = """
    defmodule NS.Page do
      use Phoenix.Component
      import NS.Islands

      def render(assigns) do
        ~H\"\"\"
        #{call}
        \"\"\"
      end
    end
    """

    Compile.compile([
      {"assets/solid/Cart.tsx", ""},
      {"lib/islands.ex", @islands},
      {"lib/page.ex", page}
    ])
  end

  describe "at a call site, LiveView's own checks" do
    test "a misspelt prop" do
      assert call(~S|<.cart itms={@items} />|) == """
             warning: missing required attribute "items" for component NS.Islands.cart/1
                 │
               7 │     <.cart itms={@items} />
                 │     ~~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)

                 warning: undefined attribute "itms" for component NS.Islands.cart/1
                 │
               7 │     <.cart itms={@items} />
                 │     ~~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "a form island without its events" do
      islands = """
      defmodule NS.Islands do
        use Gizzard

        attr :form, {:form, %{email: :string}}, required: true
        solid :cart
      end
      """

      page = """
      defmodule NS.Page do
        use Phoenix.Component
        import NS.Islands

        def render(assigns) do
          ~H\"\"\"
          <.cart form={@form} />
          \"\"\"
        end
      end
      """

      files = [{"assets/solid/Cart.tsx", ""}, {"lib/islands.ex", islands}, {"lib/page.ex", page}]

      assert Compile.compile(files) == """
             warning: missing required attribute "phx-change" for component NS.Islands.cart/1
                 │
               7 │     <.cart form={@form} />
                 │     ~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)

                 warning: missing required attribute "phx-submit" for component NS.Islands.cart/1
                 │
               7 │     <.cart form={@form} />
                 │     ~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "a missing required prop" do
      assert call(~S|<.cart currency="USD" />|) == """
             warning: missing required attribute "items" for component NS.Islands.cart/1
                 │
               7 │     <.cart currency="USD" />
                 │     ~~~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "a literal of the wrong type" do
      assert call(~S|<.cart items="none" />|) == """
             warning: attribute "items" in component NS.Islands.cart/1 must be a :list, got: "none"
                 │
               7 │     <.cart items="none" />
                 │     ~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "a literal outside values:" do
      assert call(~S|<.cart items={@items} currency="GBP" />|) == """
             warning: attribute "currency" in component NS.Islands.cart/1 must be one of ["EUR", "USD"], got: "GBP"
                 │
               7 │     <.cart items={@items} currency="GBP" />
                 │     ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
                 │
                 └─ lib/page.ex:7: (file)\
             """
    end

    test "an unknown component" do
      assert call(~S|<.crat items={@items} />|) == """
             error: undefined function crat/1 (expected NS.Page to define such a function or for it to be imported, but none are available)
                 │
               7 │     <.crat items={@items} />
                 │     ^^^^
                 │
                 └─ lib/page.ex:7:5: NS.Page.render/1


             == Compilation error in file lib/page.ex ==
             ** (CompileError) lib/page.ex: cannot compile module NS.Page (errors have been logged)\
             """
    end
  end

  describe "in a declaration" do
    test "GZ101: a component file that does not exist is a warning" do
      assert declare("attr :count, :integer\n  solid :missing") == """
             warning: gizzard GZ101: solid :missing has no Solid component. Looked for assets/solid/Missing.tsx.
                 Create it, or name another file: solid :missing, from: "shop/Missing.tsx"
                 │
               5 │   solid :missing
                 │   ~~~~~~~~~~~~~~
                 │
                 └─ lib/islands.ex:5: NS.Islands (module)\
             """
    end

    test "GZ102: a part of a type that is not a type" do
      assert declare("attr :items, {:list, :strin}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :items has type {:list, :strin}, in which :strin is not a type.

             Write one of :string, :integer, :boolean, :float, :atom, Date, Time, DateTime, NaiveDateTime, Decimal, URI, :map, :list,
             :any, %{field: type}, {Module, [:field]}, an Ash resource, a Gizzard.Type, {:list, type}, {:map, type},
             {:nullable, type}, {:page, type}, {:async, type} or {:stream, type}.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: fields that are not a list" do
      assert declare("attr :user, {Gizzard.TestApp.Org, :name}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :user has type {Gizzard.TestApp.Org, :name}, in which :name is not a type.

             The fields are a list of names: {Gizzard.TestApp.Org, [:id, relation: [:name]]}
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: a shape with string keys" do
      assert declare(~s|attr :user, %{"name" => :string}\n  solid :cart|) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :user has type %{"name" => :string}, in which "name" is not a type.

             The keys of a shape are atoms: %{name: :string}
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: an ordinary component's type" do
      assert declare("attr :rest, :global\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :rest has type :global, which cannot cross to the browser.
             Write one of :string, :integer, :boolean, :float, :atom, Date, Time, DateTime, NaiveDateTime, Decimal, URI, :map, :list,
             :any, %{field: type}, {Module, [:field]}, an Ash resource, a Gizzard.Type, {:list, type}, {:map, type},
             {:nullable, type}, {:page, type}, {:async, type} or {:stream, type}.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: a module that does not exist" do
      assert declare("attr :user, MyApp.Nope\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :user has type MyApp.Nope, and MyApp.Nope is not a struct, an Ash
             resource or a Gizzard.Type. Write one of :string, :integer, :boolean, :float, :atom, Date, Time, DateTime, NaiveDateTime, Decimal, URI, :map, :list,
             :any, %{field: type}, {Module, [:field]}, an Ash resource, a Gizzard.Type, {:list, type}, {:map, type},
             {:nullable, type}, {:page, type}, {:async, type} or {:stream, type}.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: a form that is not a shape" do
      assert declare("attr :form, {:form, :string}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :form has type {:form, :string}, in which :string is not a type.

             A form takes a shape: {:form, %{email: :string}}
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ112: a form that is not required" do
      assert declare("attr :form, {:form, %{email: :string}}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ112: attr :form is a form, which is never left out. Declare it with:

                 attr :form, {:form, %{email: :string}}, required: true
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ112: a field of a form that no control holds" do
      body =
        "attr :form, {:form, %{lines: {:list, %{meta: :map}}}}, required: true\n  solid :cart"

      assert declare(body) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ112: attr :form: the field lines.meta of the form has type :map.
             A field of a form is one of:

               :string, :boolean, :integer, :float, :atom, Date, Time, DateTime, NaiveDateTime,
               Decimal, URI, a Gizzard.Type, or {:list, type} of one of these, for a control
               {:write_only, type}, for a control whose value is submitted and never sent back
               %{field: type}, for a nested form, and {:list, %{field: type}} for a list of them
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ112: a write-only value outside a form" do
      assert declare("attr :password, {:write_only, :string}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ112: attr :password has type {:write_only, :string}, in which {:write_only, :string} cannot be. A form is a prop of
             its own, and {:write_only, type} is a field of one. Write, for example:

                 attr :password, {:form, %{password: {:write_only, :string}}}, required: true
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ102: a key: that is not an atom" do
      assert declare(~s|attr :items, {:list, %{id: :string}}, key: "id"\n  solid :cart|) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ102: attr :items has key: "id". The key names the field that identifies a row, as an
             atom: key: :code
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ103: a struct without a field list" do
      assert declare("attr :users, {:list, Gizzard.TestApp.Org}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ103: attr :users has type {:list, Gizzard.TestApp.Org}, which does not say which fields may be sent to the
             browser. List them:

                 attr :users, {:list, {Gizzard.TestApp.Org, [:id, :name]}}

             Only Ash resources can be used bare, because they mark their public attributes.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ103: a relationship without a field list" do
      assert declare("attr :account, {Gizzard.TestApp.Account, [org: [:members]]}\n  solid :cart") ==
               """
               == Compilation error in file lib/islands.ex ==
               ** (CompileError) lib/islands.ex:4: gizzard GZ103: attr :account: org.members holds a Gizzard.TestApp.Account, which does not say which
               fields may be sent to the browser. List them inside the list of fields:

                   org: [members: [:id, :name]]
                   lib/islands.ex:4: NS.Islands (module)\
               """
    end

    test "GZ104: an Ash field that is not public" do
      assert declare(
               "attr :person, {Gizzard.TestApp.Person, [:name, :internal_note]}\n  solid :cart"
             ) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :person: :internal_note is not a public field of Gizzard.TestApp.Person. Name one of :id, :name, :salary, :address, :greeting, :note_count, :notes, or mark the field `public? true`.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ104: a field that the schema does not have" do
      assert declare("attr :account, {Gizzard.TestApp.Account, [:nmae]}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :account: Gizzard.TestApp.Account has no field :nmae. Name one of :id, :name, :password_hash, :balance, :born_on, :seen_at, :role, :scores, :settings, :online, :org_id, :org, :sessions, :colleagues, :profile.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ104: a list of fields on a field that has none" do
      assert declare("attr :account, {Gizzard.TestApp.Account, [name: [:x]]}\n  solid :cart") ==
               """
               == Compilation error in file lib/islands.ex ==
               ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :account: Gizzard.TestApp.Account.name is a :string, which has no fields to name. Write it without the list.
                   lib/islands.ex:4: NS.Islands (module)\
               """
    end

    test "GZ104: a field list on a module that is not a struct, or does not exist" do
      assert declare("attr :info, {Gizzard.Info, [:x]}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :info: Gizzard.Info is not a struct, so it has no fields to name. Declare the value as a shape, %{field: type}.
                 lib/islands.ex:4: NS.Islands (module)\
             """

      assert declare("attr :info, {MyApp.Nope, [:x]}\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :info: MyApp.Nope is not an available module. Check its name and its alias.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ104: a key that a typed map does not have" do
      assert declare("attr :note, {Gizzard.TestApp.Note, [position: [:column]]}\n  solid :cart") ==
               """
               == Compilation error in file lib/islands.ex ==
               ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :note: Gizzard.TestApp.Note.position has no field :column. Name one of :label, :line.
                   lib/islands.ex:4: NS.Islands (module)\
               """
    end

    test "GZ104: a resource that holds itself, used bare" do
      assert declare("attr :tree, Gizzard.TestApp.Tree\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ104: attr :tree: Gizzard.TestApp.Tree holds itself, so it has no finite type. Name its fields:

                 attr :tree, {Gizzard.TestApp.Tree, [:id]}
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ105: a prop name with capitals" do
      assert declare("attr :firstName, :string\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ105: attr :firstName of solid :cart: a prop name has lowercase letters, digits and
             underscores only. The browser lowercases attribute names, so the component would receive
             firstname. Write, for example:

                 attr :first_name, ...
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ105: a name that solid takes" do
      assert declare("attr :id, :string\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ105: attr :id of solid :cart: solid adds :id itself.
             Remove the line, or give the prop another name.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ108: values: on a type that has none" do
      assert declare(~s|attr :tags, {:list, :string}, values: [["a"]]\n  solid :cart|) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ108: attr :tags has values:, which applies to :string, :boolean, :integer, :float and
             :atom, not to {:list, :string}. Remove values:.
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end

    test "GZ109: an island declared twice" do
      assert declare("solid :cart\n  solid :cart") == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:5: gizzard GZ109: solid :cart: cart/1 is already defined in NS.Islands.
             Give the island another name.
                 lib/islands.ex:5: NS.Islands (module)\
             """
    end

    test "GZ110: an option solid does not take" do
      assert declare(~s|solid :cart, form: "Cart.tsx"|) == """
             == Compilation error in file lib/islands.ex ==
             ** (CompileError) lib/islands.ex:4: gizzard GZ110: solid :cart has an option :form. It takes from: and ssr:, as in
             solid :cart, from: "shop/Cart.tsx", ssr: false
                 lib/islands.ex:4: NS.Islands (module)\
             """
    end
  end
end
