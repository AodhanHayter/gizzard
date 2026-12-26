defmodule Gizzard.FormUnavailableTest do
  # A form whose record has a value that the server cannot show, because the actor may not see it or because it was
  # not read. A submit of what the island shows must leave that value as it is.
  use ExUnit.Case, async: true

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Employee
  alias Gizzard.TestApp.Note
  alias Gizzard.TestApp.Person
  alias Gizzard.TestApp.Ticket
  alias Gizzard.Wire

  @admin %{role: :admin}
  @clerk %{role: :clerk}

  @site %{name: :string, alarm: :boolean}
  @leaves %{
    name: :string,
    salary: :string,
    motto: :string,
    level: :string,
    remote: :boolean,
    badges: {:list, :string}
  }
  @shape Map.merge(@leaves, %{
           office: @site,
           desks: {:list, @site},
           home: @site,
           cabins: {:list, @site}
         })

  defp employee do
    Ash.create!(
      Employee,
      %{
        name: "Ann",
        salary: "SECRET-salary",
        motto: "SECRET-motto",
        level: "SECRET-level",
        remote: true,
        badges: ["SECRET-badge"],
        office: %{name: "Oslo", alarm: true},
        desks: [%{name: "one", alarm: true}, %{name: "two", alarm: true}],
        home: %{name: "SECRET-home", alarm: true},
        cabins: [%{name: "SECRET-cabin", alarm: true}]
      },
      actor: @admin
    )
  end

  defp read(id, actor), do: Ash.get!(Employee, id, actor: actor)

  # Everything that is stored, without the structs around it.
  defp stored(id) do
    site = &Map.take(&1, [:name, :alarm])
    employee = read(id, @admin)

    employee
    |> Map.take(Map.keys(@shape))
    |> Map.merge(%{
      office: site.(employee.office),
      desks: Enum.map(employee.desks, site),
      home: site.(employee.home),
      cabins: Enum.map(employee.cabins, site)
    })
  end

  defp form(record, actor),
    do: AshPhoenix.Form.for_update(record, :update, forms: [auto?: true], actor: actor, as: "f")

  defp encode(form, shape \\ @shape),
    do: form |> Phoenix.Component.to_form() |> Wire.to_plain!({:form, shape}, [:form])

  # The params that a browser sends for a form that an island shows, with what the user typed.
  defp params(node, typed) do
    node
    |> pairs()
    |> Enum.map(fn {name, value} -> {name, typed[name] || value} end)
    |> URI.encode_query()
    |> Plug.Conn.Query.decode()
    |> Map.fetch!("f")
  end

  # A nested form or a list that is not there has no controls.
  defp pairs(nil), do: []
  defp pairs(%{"rows" => rows}), do: Enum.flat_map(rows, &pairs/1)

  defp pairs(node) do
    Enum.map(node["hidden"], &List.to_tuple/1) ++
      Enum.flat_map(Map.values(node["fields"]), &held/1) ++
      Enum.flat_map(Map.values(node["forms"]) ++ Map.values(node["lists"]), &pairs/1)
  end

  # A disabled control sends nothing. A list and a box with nothing chosen have a hidden input that says so.
  defp held(%{"unavailable" => true}), do: []
  defp held(%{"name" => name, "value" => []}), do: [{name, ""}]

  defp held(%{"name" => name, "value" => value}) when is_list(value),
    do: Enum.map(value, &{name, &1})

  defp held(%{"name" => name, "value" => value}), do: [{name, to_string(value)}]

  describe "an AshPhoenix form of a record that the actor may not see all of" do
    test "is submitted without what it does not show, which stays as it is" do
      for shape <- [@leaves, @shape] do
        id = employee().id
        before = stored(id)
        form = id |> read(@clerk) |> form(@clerk)

        # As the page does it: a change, and then a submit of the form that answered it.
        form = AshPhoenix.Form.validate(form, params(encode(form, shape), %{"f[name]" => "Bea"}))

        sent =
          params(encode(form, shape), %{"f[office][name]" => "Rome", "f[desks][0][name]" => "1st"})

        assert {:ok, _employee} = AshPhoenix.Form.submit(form, params: sent)

        assert %{name: "Bea"} = after_submit = stored(id)
        secret = [:salary, :motto, :level, :remote, :badges, :home, :cabins]
        assert Map.take(after_submit, secret) == Map.take(before, secret)
        assert after_submit.office.alarm
        assert Enum.all?(after_submit.desks, & &1.alarm)

        if shape == @shape do
          assert after_submit.office.name == "Rome"
          assert Enum.map(after_submit.desks, & &1.name) == ["1st", "two"]
        end
      end
    end

    test "says that a field is unavailable in the place of its value, and nothing of the value" do
      node = employee().id |> read(@clerk) |> form(@clerk) |> encode()

      assert node["fields"]["name"]["value"] == "Ann"

      assert node["fields"]["salary"] == %{
               "id" => "f_salary",
               "name" => "f[salary]",
               "errors" => [],
               "unavailable" => true
             }

      for name <- ~w(motto level remote badges),
          do: assert(%{"unavailable" => true} = node["fields"][name])

      refute Map.has_key?(node["fields"]["remote"], "value")

      assert %{"name" => %{"value" => "Oslo"}, "alarm" => %{"unavailable" => true}} =
               node["forms"]["office"]["fields"]

      for row <- node["lists"]["desks"]["rows"],
          do: assert(%{"unavailable" => true} = row["fields"]["alarm"])

      # A nested form and a list are absent as a whole, with their hidden inputs.
      assert node["forms"]["home"] == nil
      assert node["lists"]["cabins"] == nil
      refute JSON.encode!(node) =~ "SECRET"
    end

    test "has no exception for a write-only field, which would submit an empty box or list" do
      form = employee().id |> read(@clerk) |> form(@clerk)
      field = encode(form, %{remote: {:write_only, :boolean}})["fields"]["remote"]
      assert field["unavailable"]
      refute Map.has_key?(field, "writeOnly")
    end

    test "is as unavailable when the params have a value for it, and says nothing of an error's variables" do
      form =
        employee().id
        |> read(@clerk)
        |> form(@clerk)
        |> AshPhoenix.Form.validate(%{"name" => "Bea", "salary" => "forged", "remote" => "false"})

      node = encode(form)
      assert %{"unavailable" => true} = node["fields"]["salary"]
      assert %{"unavailable" => true} = node["fields"]["remote"]

      error = {"is not %{value}", [value: "SECRET-salary"]}
      form = %{Phoenix.Component.to_form(form) | errors: [salary: error], action: :validate}
      node = Wire.to_plain!(form, {:form, @shape}, [:form])
      assert node["fields"]["salary"]["errors"] == ["is not %{value}"]
    end

    test "shows and submits everything for an actor who may see it" do
      id = employee().id
      form = id |> read(@admin) |> form(@admin)
      node = encode(form)

      assert node["fields"]["salary"]["value"] == "SECRET-salary"
      assert node["fields"]["remote"]["value"]
      assert node["forms"]["home"]["fields"]["name"]["value"] == "SECRET-home"
      assert [_cabin] = node["lists"]["cabins"]["rows"]

      typed = %{"f[salary]" => "less", "f[remote]" => "false", "f[home][alarm]" => "false"}
      assert {:ok, _employee} = AshPhoenix.Form.submit(form, params: params(node, typed))
      assert %{salary: "less", remote: false, home: %{alarm: false}} = stored(id)
    end

    test "finds a hidden field in the member of a union" do
      place = %Ash.Union{type: :place, value: %{city: "Oslo", street: "SECRET-street"}}
      note = Ash.create!(Note, %{text: "hi", attachment: place})
      note = Ash.get!(Note, note.id, actor: @clerk)

      form =
        AshPhoenix.Form.for_update(note, :attach, forms: [auto?: true], actor: @clerk, as: "f")

      node = encode(form, %{attachment: %{city: :string, street: :string}})

      assert %{"city" => %{"value" => "Oslo"}, "street" => %{"unavailable" => true}} =
               node["forms"]["attachment"]["fields"]
    end

    # AshPhoenix raises by itself, when the application builds the form, so there is nothing to submit.
    test "a relationship that the actor may not see has no form at all" do
      ticket = Ash.create!(Ticket, %{title: "broken"})
      ticket = Ash.load!(ticket, :comments, actor: @clerk)
      assert %Ash.ForbiddenField{} = ticket.comments

      assert_raise Protocol.UndefinedError, fn ->
        AshPhoenix.Form.for_update(ticket, :rewrite_comments,
          forms: [auto?: true],
          actor: @clerk
        )
      end
    end

    test "a create form has no stored value, and every field of it is there" do
      form =
        AshPhoenix.Form.for_create(Employee, :create,
          forms: [auto?: true],
          actor: @clerk,
          as: "f",
          params: %{"office" => %{}, "desks" => %{"0" => %{}}}
        )

      node = encode(form)
      refute JSON.encode!(node) =~ "unavailable"
      assert node["fields"]["salary"]["value"] == ""
      assert node["fields"]["remote"]["value"] == false
      assert node["lists"]["cabins"]["rows"] == []

      typed = %{"f[name]" => "New", "f[salary]" => "10", "f[remote]" => "true"}
      assert {:ok, new} = AshPhoenix.Form.submit(form, params: params(node, typed))
      new = read(new.id, @admin)
      assert %{name: "New", salary: "10", remote: true, badges: []} = new
    end
  end

  describe "an AshPhoenix form of a record that was not read whole" do
    defp selected(id, fields) do
      Employee
      |> Ash.Query.select([:office, :desks, :home, :cabins] ++ fields)
      |> Ash.read!(actor: @admin)
      |> Enum.find(&(&1.id == id))
    end

    test "raises for a field that was not selected, before a submit can overwrite it" do
      id = employee().id
      form = id |> selected([:name]) |> form(@admin)

      # What it is for: AshPhoenix gives `nil`, which a box and a list submit as a value of their own.
      assert Phoenix.Component.to_form(form)[:remote].value == nil
      params = %{"name" => "Bea", "salary" => "", "remote" => "false", "badges" => [""]}
      assert {:ok, _employee} = AshPhoenix.Form.submit(form, params: params)
      assert %{salary: "SECRET-salary", remote: false, badges: []} = stored(id)

      error = assert_raise EncodeError, fn -> encode(form, %{name: :string, remote: :boolean}) end

      assert Exception.message(error) == """
             gizzard GZ301: cannot send prop `form`.

               at:  form.remote
               got: a field that is not loaded

             `remote` is not loaded, and encoding never loads data. Add load: [:remote] to the read that returns it.
             """

      # The advice holds for an attribute, and a field that the shape does not name may stay unread.
      record = employee().id |> selected([:name]) |> Ash.load!([:remote], actor: @admin)
      assert encode(form(record, @admin), %{remote: :boolean})["fields"]["remote"]["value"]
    end

    test "does not raise for a write-only field, whose value is never shown" do
      id = employee().id
      form = id |> selected([:name]) |> form(@admin)
      shape = %{name: :string, salary: {:write_only, :string}}

      assert %{"writeOnly" => true, "value" => ""} = encode(form, shape)["fields"]["salary"]
      assert {:ok, _} = AshPhoenix.Form.submit(form, params: params(encode(form, shape), %{}))
      assert stored(id).salary == "SECRET-salary"
    end

    test "does not raise when the form has a value of its own" do
      person = Ash.create!(Person, %{name: "Ann"}, authorize?: false)

      form =
        AshPhoenix.Form.for_update(person, :tag_notes,
          params: %{"notes" => ["n1"]},
          authorize?: false,
          as: "f"
        )

      assert encode(form, %{notes: {:list, :string}})["fields"]["notes"]["value"] == ["n1"]
    end
  end

  describe "an Ecto changeset of a record that was not read whole" do
    # What `Repo.one(from a in Account, select: [:id, :name])` returns: the other fields have the schema's defaults.
    # There is no repository here, so what an update would write is read from the changeset.
    defp written(shape, typed) do
      account = Ecto.put_meta(%Account{id: 1, name: "Ann"}, state: :loaded)
      cast = &Ecto.Changeset.cast(account, &1, Map.keys(shape))

      node =
        cast.(%{}) |> Phoenix.Component.to_form(as: "f") |> Wire.to_plain!({:form, shape}, [])

      cast.(params(node, typed)).changes
    end

    test "a control that holds text leaves a field that was not selected as it is" do
      shape = %{
        name: :string,
        password_hash: :string,
        balance: Decimal,
        born_on: Date,
        role: :atom
      }

      assert written(shape, %{"f[name]" => "Bea"}) == %{name: "Bea"}
    end

    # Ecto says nothing of which fields were read, so this cannot be told from a field that is empty.
    test "a list, and a box without a default, is overwritten, as with <.input>" do
      shape = %{name: :string, scores: {:list, :integer}}
      assert written(shape, %{"f[name]" => "Bea"}) == %{name: "Bea", scores: []}
    end
  end
end
