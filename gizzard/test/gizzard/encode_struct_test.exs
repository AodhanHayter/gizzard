defmodule Gizzard.EncodeStructTest do
  # The rows of the tables in design sections 6 and 6.1 that concern structs, Ecto and Ash.
  use ExUnit.Case, async: true

  require Ash.Query

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Address
  alias Gizzard.TestApp.ColumnTypes.Basket
  alias Gizzard.TestApp.Note
  alias Gizzard.TestApp.Org
  alias Gizzard.TestApp.Person
  alias Gizzard.TestApp.Profile
  alias Gizzard.TestApp.Session
  alias Gizzard.TestApp.Ticket
  alias Gizzard.Wire
  alias Phoenix.LiveView.AsyncResult

  defmodule Money do
    defstruct [:cents, :secret]
  end

  defmodule MoneyType do
    @behaviour Gizzard.Type

    @impl true
    def encode(%Money{cents: cents}), do: %{amount: cents, currency: :eur}

    @impl true
    def typescript, do: "{ amount: number; currency: string }"
  end

  defmodule LeakyType do
    @behaviour Gizzard.Type

    @impl true
    def encode(money), do: %{money: money}

    @impl true
    def typescript, do: "unknown"
  end

  defmodule Plain do
    defstruct [:name, :secret, :owner]
  end

  defp decoded(value, type), do: value |> Wire.encode!(type, [:prop]) |> JSON.decode!()

  defp message(value, type) do
    error = assert_raise EncodeError, fn -> Wire.encode!(value, type, [:prop]) end
    Exception.message(error)
  end

  defp account do
    %Account{
      id: 1,
      name: "Ann",
      password_hash: "SECRET",
      balance: Decimal.new("10.50"),
      born_on: ~D[2000-01-02],
      seen_at: ~U[2026-12-24 10:00:00Z],
      role: :admin,
      scores: [1, 2],
      settings: %{"theme" => "dark"},
      online: true,
      org: %Org{id: 7, name: "Acme", billing_key: "SECRET", members: [%Account{name: "Bo"}]},
      sessions: [%Session{id: 3, agent: "curl", token: "SECRET"}],
      profile: %Profile{bio: "hi", private_note: "SECRET"}
    }
  end

  describe "{Module, fields} of a struct" do
    test "sends the named fields of an Ecto schema, with their types from the schema" do
      type =
        {Account,
         [
           :id,
           :name,
           :balance,
           :born_on,
           :seen_at,
           :role,
           :scores,
           :settings,
           :online,
           org: [:name, members: [:name]],
           sessions: [:agent],
           profile: [:bio]
         ]}

      assert decoded(account(), type) == %{
               "id" => 1,
               "name" => "Ann",
               "balance" => "10.50",
               "born_on" => "2000-01-02",
               "seen_at" => "2026-12-24T10:00:00Z",
               "role" => "admin",
               "scores" => [1, 2],
               "settings" => %{"theme" => "dark"},
               "online" => true,
               "org" => %{"name" => "Acme", "members" => [%{"name" => "Bo"}]},
               "sessions" => [%{"agent" => "curl"}],
               "profile" => %{"bio" => "hi"}
             }
    end

    test "a column that holds NULL is null, and an absent single association is null" do
      type = {Account, [:name, :role, org: [:name], profile: [:bio]]}

      assert decoded(%Account{org: nil}, type) == %{
               "name" => nil,
               "role" => nil,
               "org" => nil,
               "profile" => nil
             }
    end

    test "follows a has_many through: to the related schema" do
      value = %Account{colleagues: [%Account{name: "Cy", password_hash: "SECRET"}]}

      assert decoded(value, {Account, [colleagues: [:name]]}) == %{
               "colleagues" => [%{"name" => "Cy"}]
             }
    end

    test "a plain struct sends the named fields as plain values" do
      value = %Plain{name: "x", secret: "SECRET", owner: %{id: 1, token: "SECRET"}}

      assert decoded(value, {Plain, [:name, owner: [:id]]}) == %{
               "name" => "x",
               "owner" => %{"id" => 1}
             }
    end

    test "a value of another struct, or a plain map, is refused" do
      for value <- [%Org{}, %{id: 1}] do
        assert message(value, {Account, [:id]}) =~
                 "expected: a %Gizzard.TestApp.Account{} struct"
      end
    end

    test "an association that was not preloaded says what to preload" do
      assert message(%Account{}, {Account, [org: [:name]]}) == """
             gizzard GZ301: cannot send prop `prop`.

               at:  prop.org
               got: an association that is not loaded

             `org` is not loaded, and encoding never loads data. Add preload: [:org] to the query that returns it.
             """

      nested = %Account{sessions: [%Session{}]}

      assert message([nested], {:list, {Account, [sessions: [account: [:name]]]}}) =~
               "Add preload: [sessions: [:account]] to the query"
    end

    test "a field the struct does not have, or a struct with no list, says so" do
      assert message(account(), {Account, [:nme]}) =~
               "Gizzard.TestApp.Account has no field :nme. Name one of"

      assert message(account(), {Account, [:org]}) =~
               "The type Gizzard.TestApp.Org does not say which fields may be sent to the browser."

      assert message(account(), {Account, [name: [:x]]}) =~
               "Gizzard.TestApp.Account.name is a :string, which has no fields to name."
    end
  end

  describe "nil in a field whose type the schema or the resource gives" do
    test "says to declare a shape, since a list of fields has no place for a type" do
      assert message(%Account{id: nil}, {Account, [:id]}) == """
             gizzard GZ301: cannot send prop `prop`.

               at:       prop.id
               expected: :integer
               got:      nil

             If it may be nil, declare a shape in place of Gizzard.TestApp.Account, with a type for each field: %{id: {:nullable, :integer}}
             """
    end

    test "the shape it suggests sends the value" do
      count = %Ash.Union{type: :count, value: nil}

      for {value, type} <- [
            {%Account{id: nil}, {Account, [:id]}},
            {%Account{org: %Org{members: [%Account{}]}}, {Account, [org: [members: [:id]]]}},
            {%Person{id: nil}, Person},
            {%Basket{origin: %{x: nil}}, {Basket, [:origin]}},
            {%Note{attachment: count}, {Note, [:attachment]}},
            {%Ticket{moods: nil}, {Ticket, [:moods]}}
          ] do
        [_, shape] = Regex.run(~r/for each field: (.*)/, message([value], {:list, type}))
        {shape, []} = Code.eval_string(shape)

        assert Wire.encode!([value], {:list, shape}, [:prop]) =~ "null"
      end
    end

    test "in a shape the hint is the type itself" do
      assert message(%Account{}, %{id: :integer}) =~ "declare it as {:nullable, :integer}."
    end
  end

  describe "a shape" do
    test "applied to a struct sends only its fields" do
      assert decoded(account(), %{name: :string, role: :atom}) == %{
               "name" => "Ann",
               "role" => "admin"
             }
    end

    test "applied to an Ash resource may name only public fields" do
      person = %Person{name: "Ann", internal_note: "SECRET"}

      assert decoded(person, %{name: :string}) == %{"name" => "Ann"}

      assert message(person, %{internal_note: :string}) == """
             gizzard GZ301: cannot send prop `prop`.

               at:  prop.internal_note

             :internal_note is not a public field of Gizzard.TestApp.Person. Leave it out of the shape, or mark the field `public? true`.
             """
    end
  end

  describe "async results" do
    test "carry the flags and the result, and never the reason of a failure" do
      type = {:async, {:list, :integer}}

      assert decoded(AsyncResult.loading(), type) == %{
               "ok" => false,
               "loading" => true,
               "failed" => false,
               "result" => nil
             }

      assert decoded(AsyncResult.ok([1]), type) == %{
               "ok" => true,
               "loading" => false,
               "failed" => false,
               "result" => [1]
             }

      failed = AsyncResult.failed(AsyncResult.loading(), {:exit, "SECRET"})

      assert decoded(failed, type) == %{
               "ok" => false,
               "loading" => false,
               "failed" => true,
               "result" => nil
             }
    end

    test "a result that does not match raises with its path" do
      assert message(AsyncResult.ok(["1"]), {:async, {:list, :integer}}) =~
               "at:       prop.result[0]"
    end
  end

  describe "a custom type" do
    test "sends what encode/1 returns, walked as plain values" do
      assert decoded(%Money{cents: 5, secret: "SECRET"}, MoneyType) == %{
               "amount" => 5,
               "currency" => "eur"
             }

      assert decoded(nil, {:nullable, MoneyType}) == nil
      assert message(nil, MoneyType) =~ "expected: Gizzard.EncodeStructTest.MoneyType"
    end

    test "cannot carry a struct out" do
      message = message(%Money{secret: "SECRET"}, LeakyType)

      assert message == """
             gizzard GZ301: cannot send prop `prop`.

               at:  prop.money
               got: a %Gizzard.EncodeStructTest.Money{} struct in what Gizzard.EncodeStructTest.LeakyType.encode/1 returned

             A custom type must return plain values: maps, lists, strings, numbers, booleans and nil.
             """
    end
  end

  describe "an Ash resource used bare" do
    test "sends its public attributes and nothing else" do
      person = read_person(%{role: :admin})

      assert decoded(person, Person) == %{
               "id" => person.id,
               "name" => "Ann",
               "salary" => "100",
               "address" => %{"city" => "Oslo", "street" => "Main"}
             }
    end

    test "sends a forbidden field as null, and never its original value" do
      person = read_person(%{role: :user})

      assert %{"salary" => nil, "address" => %{"city" => "Oslo", "street" => nil}} =
               decoded(person, Person)

      refute Wire.encode!(person, Person, [:p]) =~ "SECRET"
    end

    test "raises for a selected attribute that is not loaded" do
      person = %{read_person(%{role: :admin}) | name: %Ash.NotLoaded{field: :name}}

      assert message(person, Person) =~ "Add load: [:name] to the read"
    end

    test "refuses another struct" do
      assert message(%Org{}, Person) =~ "expected: a %Gizzard.TestApp.Person{} struct"
    end
  end

  describe "{Resource, fields}" do
    test "sends attributes, calculations, aggregates and relationships by name" do
      person = read_person(%{role: :admin}, [:greeting, :note_count, notes: [:shout]])

      type =
        {Person,
         [:name, :salary, :greeting, :note_count, notes: [:text, :shout], address: [:city]]}

      assert decoded(person, type) == %{
               "name" => "Ann",
               "salary" => "100",
               "greeting" => "Hi Ann",
               "note_count" => 1,
               "notes" => [%{"text" => "hi", "shout" => "hi!"}],
               "address" => %{"city" => "Oslo"}
             }
    end

    test "naming a field that is not public raises" do
      person = read_person(%{role: :admin})

      assert message(person, {Person, [:internal_note]}) == """
             gizzard GZ301: cannot send prop `prop`.

               at:  prop

             :internal_note is not a public field of Gizzard.TestApp.Person. Name one of :id, :name, :salary, :address, :greeting, :note_count, :notes, or mark the field `public? true`.
             """

      assert message(person, {Person, [:private_greeting]}) =~ "is not a public field"
    end

    test "what is not loaded says the load: to add, through relationships" do
      assert message(read_person(%{role: :admin}), {Person, [:greeting]}) == """
             gizzard GZ301: cannot send prop `prop`.

               at:  prop.greeting
               got: a field that is not loaded

             `greeting` is not loaded, and encoding never loads data. Add load: [:greeting] to the read that returns it.
             """

      person = read_person(%{role: :admin}, [:notes])

      assert message([person], {:list, {Person, [notes: [:shout]]}}) =~
               "at:  prop[0].notes[0].shout"

      assert message([person], {:list, {Person, [notes: [:shout]]}}) =~
               "Add load: [notes: [:shout]] to the read"
    end
  end

  describe "an Ash calculation with field?: false, which has no key in the struct" do
    test "is sent from the record's calculations when it is named" do
      ticket = read_ticket(%{title: "t", internal: "SECRET"}, load: [:score, :private_score])

      assert decoded(ticket, {Ticket, [:title, :score]}) == %{"title" => "t", "score" => 1}
      assert decoded(ticket, %{score: :integer}) == %{"score" => 1}
      refute Map.has_key?(decoded(ticket, Ticket), "score")
    end

    test "says what to load when it is not loaded, and prints nothing of the record" do
      ticket = read_ticket(%{title: "t", internal: "SECRET"})

      for type <- [{Ticket, [:score]}, %{score: :integer}] do
        assert message(ticket, type) == """
               gizzard GZ301: cannot send prop `prop`.

                 at:  prop.score
                 got: a field that is not loaded

               `score` is not loaded, and encoding never loads data. Add load: [:score] to the read that returns it.
               """
      end
    end

    test "is refused when it is not public" do
      ticket = read_ticket(%{title: "t"}, load: [:private_score])

      for type <- [{Ticket, [:private_score]}, %{private_score: :integer}],
          do: assert(message(ticket, type) =~ ":private_score is not a public field of")
    end
  end

  describe "Ash pages" do
    test "offset and keyset pages are built from their public fields, never rerun" do
      person = read_person(%{role: :admin})
      query = Ash.Query.filter(Person, id == ^person.id)
      actor = %{role: :admin, token: "SECRET"}

      offset = Ash.read!(query, actor: actor, page: [limit: 1, offset: 0, count: true])

      assert decoded(offset, {:page, {Person, [:name]}}) == %{
               "results" => [%{"name" => "Ann"}],
               "hasMore" => false,
               "count" => 1,
               "limit" => 1,
               "offset" => 0
             }

      [first] = offset.results
      keyset = Ash.read!(query, actor: actor, page: [limit: 1, after: first.__metadata__.keyset])

      assert decoded(keyset, {:page, Person}) == %{
               "results" => [],
               "hasMore" => false,
               "count" => nil,
               "limit" => 1,
               "before" => nil,
               "after" => first.__metadata__.keyset
             }
    end

    test "a list is not a page" do
      assert message([], {:page, :string}) =~ "expected: {:page, :string}\n  got:      a list"
    end
  end

  describe "Ash types" do
    test "ci_strings, enums, typed maps and unions" do
      note =
        read_note(%{
          text: "t",
          tag: "Ab",
          mood: :sad,
          position: %{line: 2},
          attachment: %{city: "Rome", street: "SECRET", door_code: "SECRET"}
        })

      assert decoded(note, Note) == %{
               "id" => note.id,
               "text" => "t",
               "tag" => "Ab",
               "mood" => "sad",
               "position" => %{"line" => 2, "label" => nil},
               "attachment" => %{
                 "type" => "place",
                 "value" => %{"city" => "Rome", "street" => nil}
               }
             }

      assert %{"attachment" => %{"type" => "count", "value" => 4}} =
               decoded(read_note(%{text: "t", attachment: 4}), Note)
    end

    test "a ci_string under :string or in an untyped value is unwrapped" do
      value = %Ash.CiString{string: "Ab"}

      assert decoded(value, :string) == "Ab"
      assert decoded(%{a: value}, :map) == %{"a" => "Ab"}
    end

    test "a forbidden field in an untyped value is null" do
      forbidden = %Ash.ForbiddenField{original_value: "SECRET"}

      assert decoded(%{a: forbidden}, :map) == %{"a" => nil}
      assert decoded(forbidden, :integer) == nil
    end

    test "an embedded resource used in a field list is checked against its public fields" do
      person = read_person(%{role: :admin})

      assert message(person, {Person, [address: [:door_code]]}) =~
               ":door_code is not a public field of Gizzard.TestApp.Address"

      assert message(%Address{}, {Address, [:door_code]}) =~ "is not a public field"
    end
  end

  defp read_person(actor, load \\ []) do
    person =
      Ash.create!(
        Person,
        %{
          name: "Ann",
          salary: if(actor.role == :admin, do: "100", else: "SECRET-salary"),
          internal_note: "SECRET-note",
          address: %{
            city: "Oslo",
            street: if(actor.role == :admin, do: "Main", else: "SECRET-street"),
            door_code: "SECRET-door"
          }
        },
        authorize?: false
      )

    Ash.create!(Note, %{text: "hi", person_id: person.id}, authorize?: false)

    Person
    |> Ash.Query.filter(id == ^person.id)
    |> Ash.read_one!(actor: actor, load: load)
  end

  defp read_ticket(attributes, opts \\ []) do
    ticket = Ash.create!(Ticket, attributes, authorize?: false)
    Ticket |> Ash.Query.filter(id == ^ticket.id) |> Ash.read_one!(opts)
  end

  defp read_note(attributes) do
    note = Ash.create!(Note, attributes, authorize?: false)
    Note |> Ash.Query.filter(id == ^note.id) |> Ash.read_one!()
  end
end
