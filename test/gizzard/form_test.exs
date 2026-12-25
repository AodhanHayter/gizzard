defmodule Gizzard.FormTest do
  # What a `{:form, shape}` prop sends, for a map, an Ecto changeset and an AshPhoenix form. Not async: the
  # translation of errors is application configuration.
  use ExUnit.Case, async: false

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Checkout
  alias Gizzard.TestApp.Person
  alias Gizzard.TestApp.Purchase
  alias Gizzard.Wire

  @line %{name: :string, qty: :integer}

  @shape %{
    email: :string,
    note: :string,
    count: :integer,
    due: Date,
    express: :boolean,
    tags: {:list, :string},
    password: {:write_only, :string},
    address: %{city: :string},
    lines: {:list, @line}
  }

  defp encode(form, shape \\ @shape), do: Wire.to_plain!(form, {:form, shape}, [:form])

  defp field(node, name), do: node["fields"][name]
  defp values(node), do: Map.new(node["fields"], fn {name, field} -> {name, field["value"]} end)
  defp rows(node, name \\ "lines"), do: node["lists"][name]["rows"]
  defp names(node), do: Enum.map(rows(node), &field(&1, "name")["value"])

  describe "an Ecto changeset" do
    defp checkout do
      lines =
        for {name, id} <- Enum.with_index(~w(a b c), 1),
            do: %Checkout.Line{id: id, name: name, qty: id, position: id - 1, internal: "SECRET"}

      %Checkout{
        id: 7,
        email: "a@b",
        note: nil,
        count: 2,
        due: ~D[2026-03-04],
        express: true,
        tags: ["x", "y"],
        internal: "SECRET",
        password_hash: "SECRET",
        address: %Checkout.Address{id: 9, city: "Oslo", internal: "SECRET"},
        lines: lines
      }
      |> Ecto.put_meta(state: :loaded)
    end

    defp changed(params, opts \\ []) do
      Keyword.get_lazy(opts, :data, &checkout/0)
      |> Checkout.changeset(params)
      |> Map.put(:action, Keyword.get(opts, :action, :validate))
      |> Phoenix.Component.to_form(as: "f")
    end

    test "sends the values of the declared fields as controls hold them" do
      node = encode(changed(%{}, action: nil))

      assert node["id"] == "f"
      assert node["valid"]

      assert values(node) == %{
               "email" => "a@b",
               "note" => "",
               "count" => "2",
               "due" => "2026-03-04",
               "express" => true,
               "tags" => ["x", "y"],
               "password" => ""
             }

      assert field(node, "tags")["name"] == "f[tags][]"

      assert field(node, "email") == %{
               "id" => "f_email",
               "name" => "f[email]",
               "value" => "a@b",
               "errors" => []
             }

      assert field(node, "password")["writeOnly"]
      assert values(node["forms"]["address"]) == %{"city" => "Oslo"}
      assert names(node) == ["a", "b", "c"]
      assert hd(rows(node))["id"] == "f_lines_0"
      assert field(hd(rows(node)), "name")["name"] == "f[lines][0][name]"
    end

    test "has the hidden inputs that the source needs, and no other" do
      node = encode(changed(%{}))

      assert node["hidden"] == [["f[id]", "7"]]
      assert node["forms"]["address"]["hidden"] == [["f[address][id]", "9"]]

      assert hd(rows(node))["hidden"] == [
               ["f[lines][0][_persistent_id]", "0"],
               ["f[lines][0][id]", "1"]
             ]
    end

    test "names the params that add, remove and reorder rows" do
      list = encode(changed(%{}))["lists"]["lines"]

      assert Map.take(list, ["name", "sort", "drop", "add", "order"]) == %{
               "name" => "f[lines]",
               "sort" => "f[lines_sort][]",
               "drop" => "f[lines_drop][]",
               "add" => ["f[lines_sort][]", "new"],
               "order" => "sequence"
             }
    end

    test "keeps text that is not of the field's type, and shows errors of used fields only" do
      node =
        encode(
          changed(%{
            "email" => "nope",
            "count" => "abc",
            "due" => "",
            "_unused_due" => ""
          })
        )

      refute node["valid"]
      assert field(node, "count")["value"] == "abc"
      assert field(node, "count")["errors"] == ["is invalid"]
      assert field(node, "email")["errors"] == ["must have an @"]
      assert field(node, "due")["errors"] == []
      assert field(node, "note")["errors"] == []
    end

    test "is not valid when only an unused field has an error" do
      node = encode(changed(%{"email" => "", "_unused_email" => ""}))

      assert field(node, "email")["errors"] == []
      refute node["valid"]
    end

    test "puts errors on the right row, and rows keep their id when they move and go" do
      params = %{
        "lines" => %{
          "0" => %{"_persistent_id" => "0", "id" => "1", "name" => "a", "qty" => "1"},
          "1" => %{"_persistent_id" => "1", "id" => "2", "name" => "", "qty" => "2"},
          "2" => %{"_persistent_id" => "2", "id" => "3", "name" => "c", "qty" => "-1"}
        },
        "lines_sort" => ["2", "0", "1"]
      }

      node = encode(changed(params))
      assert names(node) == ["c", "a", ""]
      assert Enum.map(rows(node), & &1["id"]) == ["f_lines_2", "f_lines_0", "f_lines_1"]

      assert Enum.map(rows(node), &field(&1, "qty")["errors"]) == [
               ["must be greater than 0"],
               [],
               []
             ]

      assert field(Enum.at(rows(node), 2), "name")["errors"] == ["can't be blank"]

      node = encode(changed(Map.put(params, "lines_drop", ["0"])))
      assert names(node) == ["c", ""]
      assert Enum.map(rows(node), & &1["id"]) == ["f_lines_2", "f_lines_1"]
      assert field(Enum.at(rows(node), 1), "name")["errors"] == ["can't be blank"]
    end

    test "a new row gets an id that no other row has" do
      params = %{
        "lines" => %{"0" => %{"_persistent_id" => "1", "id" => "2", "name" => "b"}},
        "lines_sort" => ["0", "new"]
      }

      assert Enum.map(rows(encode(changed(params))), & &1["id"]) == ["f_lines_1", "f_lines_2"]
    end

    test "a list without rows says so with an empty drop param" do
      node = encode(changed(%{"lines_drop" => ["", "0", "1", "2"]}))

      assert rows(node) == []
      assert ["f[lines_drop][]", ""] in node["hidden"]
    end

    test "a new record has no rows, and no hidden id" do
      node = encode(changed(%{}, data: %Checkout{}, action: nil))

      assert rows(node) == []
      assert node["hidden"] == [["f[lines_drop][]", ""]]
      assert values(node["forms"]["address"]) == %{"city" => ""}
    end

    test "an association that was not preloaded raises, and says what to preload" do
      data = %{checkout() | lines: %Ecto.Association.NotLoaded{__field__: :lines}}
      form = data |> Ecto.Changeset.change() |> Phoenix.Component.to_form(as: "f")

      error = assert_raise EncodeError, fn -> encode(form) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:  form.lines
               got: an association that is not loaded

             `lines` is not loaded, and encoding never loads data. Add preload: [:lines] to the query that returns it.
             """
    end

    test "an association declared as a control raises the same" do
      data = %{checkout() | address: %Ecto.Association.NotLoaded{__field__: :address}}
      form = data |> Ecto.Changeset.change() |> Phoenix.Component.to_form(as: "f")

      assert_raise EncodeError, ~r/Add preload: \[:address\]/, fn ->
        encode(form, %{address: :string})
      end
    end
  end

  describe "a map" do
    defp map_form(params, opts \\ []),
      do: Phoenix.Component.to_form(params, [as: "f"] ++ opts)

    test "sends values, nested forms and lists" do
      params = %{
        "email" => "a@b",
        "express" => "true",
        "tags" => ["", "x"],
        "address" => %{"city" => "Oslo"},
        "lines" => %{"0" => %{"name" => "a", "qty" => 1}},
        "other" => "SECRET"
      }

      node = encode(map_form(params))

      assert field(node, "email")["value"] == "a@b"
      assert field(node, "express")["value"]
      assert field(node, "tags")["value"] == ["x"]
      assert values(node["forms"]["address"]) == %{"city" => "Oslo"}
      assert values(hd(rows(node))) == %{"name" => "a", "qty" => "1"}
      assert node["hidden"] == []
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "shows the errors that the form was given, for used fields" do
      errors = [email: {"is taken", []}, note: {"is odd", []}]
      node = encode(map_form(%{"email" => "a@b"}, errors: errors, action: :validate))

      assert field(node, "email")["errors"] == ["is taken"]
      assert field(node, "note")["errors"] == []
      refute node["valid"]
    end
  end

  describe "an AshPhoenix form" do
    defp purchase(extra \\ %{}) do
      Ash.create!(
        Purchase,
        Map.merge(
          %{
            email: "a@b",
            count: 2,
            tags: ["x"],
            password_hash: "SECRET",
            internal: "SECRET",
            address: %{city: "Oslo", internal: "SECRET"},
            lines: [%{name: "a", qty: 1, internal: "SECRET"}, %{name: "b", qty: 2}]
          },
          extra
        )
      )
    end

    defp update_form(record),
      do: AshPhoenix.Form.for_update(record, :update, forms: [auto?: true], as: "f")

    defp ash(form, params),
      do: form |> AshPhoenix.Form.validate(params) |> Phoenix.Component.to_form()

    test "sends the declared fields, nested forms of embedded resources, and the hidden inputs" do
      record = purchase()
      node = record |> update_form() |> Phoenix.Component.to_form() |> encode()

      assert field(node, "email")["value"] == "a@b"
      assert field(node, "count")["value"] == "2"
      assert field(node, "tags")["value"] == ["x"]
      assert field(node, "express")["value"] == false
      assert values(node["forms"]["address"]) == %{"city" => "Oslo"}
      assert names(node) == ["a", "b"]
      assert ["f[id]", record.id] in node["hidden"]
      assert ["f[_form_type]", "update"] in node["hidden"]

      [first | _] = rows(node)
      assert ["f[lines][0][id]", hd(record.lines).id] in first["hidden"]
      assert ["f[lines][0][_persistent_id]", "0"] in first["hidden"]
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "names AshPhoenix's params for rows" do
      list = encode(purchase() |> update_form() |> Phoenix.Component.to_form())["lists"]["lines"]

      assert Map.take(list, ["sort", "drop", "add", "order"]) == %{
               "sort" => "f[_sort_lines][]",
               "drop" => "f[_drop_lines][]",
               "add" => ["f[_add_lines]", "end"],
               "order" => "positions"
             }
    end

    test "keeps invalid text, and puts errors on the right row" do
      node =
        purchase()
        |> update_form()
        |> ash(%{
          "email" => "nope",
          "count" => "abc",
          "lines" => %{
            "0" => %{"name" => "a", "qty" => "1"},
            "1" => %{"name" => "b", "qty" => "0"}
          }
        })
        |> encode()

      refute node["valid"]
      assert field(node, "count")["value"] == "abc"
      assert field(node, "count")["errors"] == ["is invalid"]
      assert field(node, "email")["errors"] == ["must have an @"]

      assert Enum.map(rows(node), &field(&1, "qty")["errors"]) == [
               [],
               ["must be greater than or equal to 1"]
             ]
    end

    test "never sends a write-only argument, but sends its errors" do
      node =
        purchase()
        |> update_form()
        |> ash(%{"password" => "SECRET"})
        |> encode()

      assert field(node, "password")["value"] == ""
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "nests the member of a union, with its hidden type" do
      form =
        purchase(%{gift: %{kind: :card, message: "hi", internal: "SECRET"}})
        |> update_form()
        |> Phoenix.Component.to_form()

      node = encode(form, %{gift: %{message: :string}})

      assert values(node["forms"]["gift"]) == %{"message" => "hi"}
      assert ["f[gift][_union_type]", "card"] in node["forms"]["gift"]["hidden"]
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "sends no nested form for an embedded value that is not there" do
      form = purchase(%{address: nil}) |> update_form() |> Phoenix.Component.to_form()

      assert encode(form)["forms"]["address"] == nil
    end

    test "a relationship that the form source has no forms for raises" do
      person = Ash.create!(Person, %{name: "Ann"}, authorize?: false)

      form =
        person
        |> AshPhoenix.Form.for_update(:update, authorize?: false)
        |> Phoenix.Component.to_form()

      error =
        assert_raise EncodeError, fn -> encode(form, %{notes: {:list, %{text: :string}}}) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:       form.notes
               expected: nested forms
               got:      AshPhoenix.Form.NoFormConfigured from the form's source

             For an Ecto changeset, the field must be an association that the query preloads, or an embed. For an AshPhoenix form, load a relationship and configure the nested form: AshPhoenix.Form.for_update(record, :update, forms: [auto?: true]).
             """
    end

    # A limit of AshPhoenix, which `<.inputs_for>` shares: its source gives no forms, and no sign of why.
    test "a relationship that was not loaded has no rows" do
      person = Ash.create!(Person, %{name: "Ann"}, authorize?: false)

      form =
        person
        |> AshPhoenix.Form.for_update(:rewrite_notes, forms: [auto?: true], authorize?: false)
        |> Phoenix.Component.to_form()

      assert rows(encode(form, %{notes: {:list, %{text: :string}}}), "notes") == []
    end
  end

  describe "what is refused" do
    test "a value that is not a form" do
      error = assert_raise EncodeError, fn -> encode(%{"email" => "SECRET"}) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:       form
               expected: a %Phoenix.HTML.Form{} struct
               got:      a map

             Build it with to_form/2, as for <.form for={@form}>.
             """
    end

    test "a control's value that no control can hold, without printing it" do
      form = Phoenix.Component.to_form(%{"email" => %{"deep" => "SECRET"}}, as: "f")
      error = assert_raise EncodeError, fn -> encode(form) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:       form.email
               expected: :string
               got:      a map
             """
    end
  end

  describe "errors" do
    defp with_translation(value) do
      Application.put_env(:gizzard, :translate_error, value)
      on_exit(fn -> Application.delete_env(:gizzard, :translate_error) end)
    end

    defp error_form(error),
      do: Phoenix.Component.to_form(%{"email" => "x"}, as: "f", errors: [email: error])

    def translate({message, opts}), do: "translated #{message} #{opts[:count]}"
    def boom(_error), do: raise("SECRET")

    test "are interpolated when nothing translates them" do
      node = encode(error_form({"at most %{count} of %{kind}", [count: 3, secret: "SECRET"]}))

      assert field(node, "email")["errors"] == ["at most 3 of %{kind}"]
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "go through the function that the configuration names" do
      with_translation({__MODULE__, :translate})

      assert field(encode(error_form({"too long", [count: 3]})), "email")["errors"] == [
               "translated too long 3"
             ]
    end

    test "a translation that raises prints neither the error nor what was raised" do
      with_translation({__MODULE__, :boom})
      error = assert_raise EncodeError, fn -> encode(error_form({"SECRET", []})) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:       form.email
               expected: config :gizzard, :translate_error to name a {module, function} of one argument
               got:      an error that could not be translated: RuntimeError
             """
    end
  end
end
