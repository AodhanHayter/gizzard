defmodule Gizzard.AshHazardsTest do
  # What Ash hands an encoder, on the versions in mix.lock. Each test names one way a value could reach the
  # browser that no declaration named. These are experiments E6 and E7 of
  # docs/research/prior-art/elixir-landscape.md, kept so that an upgrade of Ash reruns them.
  use ExUnit.Case, async: true

  require Ash.Query

  alias Gizzard.TestApp.Note
  alias Gizzard.TestApp.Person

  @admin %{role: :admin, token: "SECRET-actor"}
  @user %{role: :user, token: "SECRET-actor"}

  setup do
    person =
      Ash.create!(
        Person,
        %{
          name: "Ann",
          salary: "SECRET-salary",
          internal_note: "SECRET-private",
          address: %{city: "Oslo", street: "SECRET-street", door_code: "SECRET-door"}
        },
        authorize?: false
      )

    Ash.create!(Note, %{text: "hi", person_id: person.id}, authorize?: false)

    %{query: Ash.Query.filter(Person, id == ^person.id)}
  end

  test "a record read by a normal action carries its private attributes", %{query: query} do
    assert [record] = Ash.read!(query, actor: @user)

    assert record.internal_note == "SECRET-private"
    assert record.address.door_code == "SECRET-door"
  end

  test "a record carries internal maps beside its attributes", %{query: query} do
    assert [record] = Ash.read!(query, actor: @user)

    for key <- [:__meta__, :__metadata__, :calculations, :aggregates] do
      assert is_map(Map.fetch!(record, key)), "no #{key}"
    end

    assert record.__metadata__.keyset
  end

  test "an unloaded relationship, calculation or aggregate is a truthy %Ash.NotLoaded{}", %{
    query: query
  } do
    assert [record] = Ash.read!(query, actor: @user)

    assert %Ash.NotLoaded{type: :relationship, field: :notes} = record.notes
    assert %Ash.NotLoaded{type: :calculation, field: :greeting} = record.greeting
    assert %Ash.NotLoaded{type: :aggregate, field: :note_count} = record.note_count
  end

  test "a forbidden attribute is a truthy %Ash.ForbiddenField{}", %{query: query} do
    assert [record] = Ash.read!(query, actor: @user)

    assert %Ash.ForbiddenField{field: :salary, original_value: nil} = record.salary
  end

  test "a field an embedded resource forbids keeps the real value in original_value, which inspect hides",
       %{query: query} do
    assert [record] = Ash.read!(query, actor: @user)

    assert %Ash.ForbiddenField{original_value: "SECRET-street"} = record.address.street
    refute inspect(record.address.street) =~ "SECRET"
  end

  test "an offset page keeps the query and the actor in rerun", %{query: query} do
    page = Ash.read!(query, actor: @user, page: [limit: 1, offset: 0, count: true])

    assert %Ash.Page.Offset{results: [_], more?: false, count: 1, limit: 1, offset: 0} = page
    assert {%Ash.Query{}, options} = page.rerun
    assert options[:actor] == @user
  end

  test "a keyset page keeps the query and the actor in rerun", %{query: query} do
    %{results: [record]} = Ash.read!(query, actor: @user, page: [limit: 1])
    page = Ash.read!(query, actor: @user, page: [limit: 1, after: record.__metadata__.keyset])

    assert %Ash.Page.Keyset{results: [], more?: false, limit: 1, before: nil} = page
    assert {%Ash.Query{}, options} = page.rerun
    assert options[:actor] == @user
  end

  test "an AshPhoenix form's data is the record, private attributes and forbidden fields included",
       %{query: query} do
    [record] = Ash.read!(query, actor: @user)

    form =
      record
      |> AshPhoenix.Form.for_update(:update, actor: @user)
      |> Phoenix.Component.to_form()

    assert form.data.internal_note == "SECRET-private"
    assert %Ash.ForbiddenField{} = form.data.salary

    # What an encoder that walks `form.data` with `Map.from_struct/1` would send in place of a value.
    assert %{type: :attribute, field: :salary, original_value: nil} =
             Map.from_struct(form.data.salary)

    assert form.source.opts[:actor] == @user
  end

  test "an admin reads what the field policies hide", %{query: query} do
    assert [record] = Ash.read!(query, actor: @admin)

    assert record.salary == "SECRET-salary"
    assert record.address.street == "SECRET-street"
  end
end
