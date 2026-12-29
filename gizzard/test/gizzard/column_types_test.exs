defmodule Gizzard.ColumnTypesTest do
  # The types that a field list takes from Ecto and Ash beyond the common ones, as the browser is told of them
  # and as their values are sent.
  use ExUnit.Case, async: true

  alias Gizzard.TestApp.ColumnTypes.Basket
  alias Gizzard.TestApp.ColumnTypes.Order
  alias Gizzard.TestApp.Comment
  alias Gizzard.TestApp.Ticket
  alias Gizzard.TypeScript
  alias Gizzard.Wire

  test "Ecto enum arrays, typed maps, UUIDs and a custom column type that is a Gizzard.Type" do
    type = {Order, [:kinds, :prices, :total, :code]}

    assert TypeScript.type(type) == """
           {
             readonly kinds: ReadonlyArray<"gift" | "rush"> | null;
             readonly prices: Record<string, string> | null;
             readonly total: number | null;
             readonly code: string | null;
           }\
           """

    order = %Order{kinds: [:rush], prices: %{"tea" => Decimal.new("1.50")}, total: 150}

    assert Wire.to_plain!(order, type, [:order]) == %{
             "kinds" => ["rush"],
             "prices" => %{"tea" => "1.50"},
             "total" => 1.5,
             "code" => nil
           }
  end

  test "Ash new types, constrained atoms, struct instances and aggregates" do
    type =
      {Basket, [:slug, :origin, :kind, :tags, :gift, :total, :first_title, :titles, :any_line]}

    assert TypeScript.type(type) == """
           {
             readonly slug: string;
             readonly origin: {
               readonly x: number;
             };
             readonly kind: "a" | "b";
             readonly tags: ReadonlyArray<string>;
             readonly gift: {
               readonly city: string | null;
               readonly street: string | null;
             } | null;
             readonly total: string | null;
             readonly first_title: string | null;
             readonly titles: ReadonlyArray<string>;
             readonly any_line: boolean;
           }\
           """

    basket = %Basket{
      slug: "tea",
      origin: %{x: 1},
      kind: :a,
      tags: [%Ash.CiString{string: "Hot"}],
      gift: nil,
      total: Decimal.new("2.5"),
      first_title: nil,
      titles: ["Tea"],
      any_line: true
    }

    assert Wire.to_plain!(basket, type, [:basket]) == %{
             "slug" => "tea",
             "origin" => %{"x" => 1},
             "kind" => "a",
             "tags" => ["Hot"],
             "gift" => nil,
             "total" => "2.5",
             "first_title" => nil,
             "titles" => ["Tea"],
             "any_line" => true
           }
  end

  test "an Ash enum whose values are strings" do
    ticket = Ash.create!(Ticket, %{status: "open"}, authorize?: false)

    assert TypeScript.type({Ticket, [:status]}) =~ ~s(readonly status: "open" | "closed" | null;)
    assert %{"status" => "open"} = Wire.to_plain!(ticket, Ticket, [:ticket])
  end

  test "an aggregate has the constraints of the field that it reads" do
    type = {Ticket, [:latest, :mood, :moods]}

    assert TypeScript.type(type) == """
           {
             readonly latest: {
               readonly type: "count";
               readonly value: number;
             } | {
               readonly type: "link";
               readonly value: string;
             } | null;
             readonly mood: "happy" | "sad" | null;
             readonly moods: ReadonlyArray<"happy" | "sad">;
           }\
           """

    ticket = Ash.create!(Ticket, %{}, authorize?: false)
    comment = %{ticket_id: ticket.id, attachment: 4, mood: :sad}
    Ash.create!(Comment, comment, authorize?: false)
    ticket = Ash.load!(ticket, [:latest, :mood, :moods], authorize?: false)

    assert Wire.to_plain!(ticket, type, [:ticket]) == %{
             "latest" => %{"type" => "count", "value" => 4},
             "mood" => "sad",
             "moods" => ["sad"]
           }
  end

  test "an array with nil_items?: true, and a list aggregate with include_nil?: true, may hold null" do
    type = {Ticket, [:labels, :all_moods]}

    ticket = Ash.create!(Ticket, %{labels: ["a", nil]}, authorize?: false)
    Ash.create!(Comment, %{ticket_id: ticket.id}, authorize?: false)
    ticket = Ash.load!(ticket, [:all_moods], authorize?: false)

    assert Wire.to_plain!(ticket, type, [:ticket]) == %{
             "labels" => ["a", nil],
             "all_moods" => [nil]
           }

    assert TypeScript.type(type) == """
           {
             readonly labels: ReadonlyArray<string | null> | null;
             readonly all_moods: ReadonlyArray<"happy" | "sad" | null>;
           }\
           """
  end

  test "a custom aggregate has the type it declares" do
    assert TypeScript.type({Ticket, [:texts]}) =~ "readonly texts: string | null;"

    assert Wire.to_plain!(%Ticket{texts: "a, b"}, {Ticket, [:texts]}, [:t]) == %{
             "texts" => "a, b"
           }
  end

  test "a has_many whose read may be forbidden, which Ash then replaces, may be null" do
    type = {Ticket, [comments: [:text]]}
    ticket = Ash.create!(Ticket, %{}, authorize?: false)

    comment = Ash.create!(Comment, %{text: "hi", ticket_id: ticket.id}, authorize?: false)
    admin = Ash.load!(ticket, [:comments], actor: %{role: :admin})
    user = Ash.load!(ticket, [:comments], actor: %{role: :user})

    assert %Ash.ForbiddenField{} = user.comments
    assert Wire.to_plain!(user, type, [:ticket]) == %{"comments" => nil}
    assert Wire.to_plain!(admin, type, [:ticket]) == %{"comments" => [%{"text" => comment.text}]}

    assert TypeScript.type(type) == """
           {
             readonly comments: ReadonlyArray<{
               readonly text: string | null;
             }> | null;
           }\
           """
  end
end
