defmodule Gizzard.WireTest do
  use ExUnit.Case, async: true

  alias Gizzard.EncodeError
  alias Gizzard.Wire

  @max_safe 9_007_199_254_740_991

  defp decoded(value, type), do: value |> Wire.encode!(type, [:prop]) |> JSON.decode!()

  defp message(value, type) do
    error = assert_raise EncodeError, fn -> Wire.encode!(value, type, [:items]) end
    Exception.message(error)
  end

  describe "values that match their type" do
    test "scalars" do
      assert decoded("a \"quoted\" <b> & ünï 🎉", :string) == "a \"quoted\" <b> & ünï 🎉"
      assert decoded(true, :boolean) == true
      assert decoded(@max_safe, :integer) == @max_safe
      assert decoded(-@max_safe, :integer) == -@max_safe
      assert decoded(1.5, :float) == 1.5
      assert decoded(:draft, :atom) == "draft"
    end

    test "dates, decimals and URIs become strings" do
      assert decoded(~D[2026-12-24], Date) == "2026-12-24"
      assert decoded(~T[13:45:00], Time) == "13:45:00"
      assert decoded(~U[2026-12-24 13:45:00Z], DateTime) == "2026-12-24T13:45:00Z"
      assert decoded(~N[2026-12-24 13:45:00], NaiveDateTime) == "2026-12-24T13:45:00"
      assert decoded(Decimal.new("1E+3"), Decimal) == "1000"
      assert decoded(URI.parse("https://example.com/a?b=1"), URI) == "https://example.com/a?b=1"
    end

    test "nil is null only where the type says it may be" do
      assert Wire.encode!(nil, {:nullable, :string}, [:note]) == "null"
      assert Wire.encode!("x", {:nullable, :string}, [:note]) == ~s("x")

      for type <- [:string, :boolean, :integer, :float, :atom, :map, :list, %{id: :integer}] do
        assert_raise EncodeError, fn -> Wire.encode!(nil, type, [:note]) end
      end
    end

    test "lists, maps and shapes" do
      assert decoded([1, 2], {:list, :integer}) == [1, 2]
      assert decoded(%{a: 1, b: 2}, {:map, :integer}) == %{"a" => 1, "b" => 2}
      assert decoded(%{7 => "x"}, {:map, :string}) == %{"7" => "x"}
      assert decoded(%{id: 1, hidden: 2}, %{id: :integer}) == %{"id" => 1}

      assert decoded(%{a: [1, %{b: nil}], c: :d}, :map) == %{
               "a" => [1, %{"b" => nil}],
               "c" => "d"
             }

      assert decoded([1, "a", nil], :list) == [1, "a", nil]
    end

    test "to_plain!/3 gives terms that another JSON library can encode" do
      assert Wire.to_plain!(
               %{at: ~D[2026-12-24], tags: [:a]},
               %{at: Date, tags: {:list, :atom}},
               [
                 :x
               ]
             ) == %{"at" => "2026-12-24", "tags" => ["a"]}
    end
  end

  describe "values that do not match" do
    test "the message names the path, the type and the value" do
      items = [%{id: "a1", qty: "2"}]

      assert message(items, {:list, %{id: :string, qty: :integer}}) == """
             gizzard GZ301: cannot send prop `items`.

               at:       items[0].qty
               expected: :integer
               got:      a string of 1 byte
             """
    end

    test "a string or a binary is described and never quoted, since it may be a token" do
      token = "SECRET-token"

      for {type, field} <- [
            {%{id: :integer}, "got:      a string of 12 bytes"},
            {:integer, "got:      a string of 12 bytes"},
            {{:values, :string, ["a"]}, "got:      a string of 12 bytes"},
            {Date, "got:      a string of 12 bytes"}
          ] do
        text = message(token, type)
        assert text =~ field
        refute text =~ "SECRET"
      end

      assert message(<<0xFF, 0xFE>>, :integer) =~ "got:      a binary of 2 bytes"
      assert message(<<1::3>>, :any) =~ "got: a bitstring of 3 bits"
      assert message(%{<<1::3>> => 1}, :map) =~ "got:      a bitstring of 3 bits as a key"
    end

    test "numbers, booleans, atoms and nil are printed as they are" do
      for {value, text} <- [
            {12, "12"},
            {1.5, "1.5"},
            {true, "true"},
            {:draft, ":draft"},
            {nil, "nil"}
          ] do
        assert message(value, Date) =~ "got:      #{text}\n"
      end
    end

    test "a missing field" do
      assert message([%{}], {:list, %{id: :string}}) =~ """
               at:       items[0].id
               expected: :string
               got:      no :id key
             """
    end

    test "an integer that JavaScript would round" do
      for value <- [@max_safe + 1, -@max_safe - 1] do
        assert message(value, :integer) =~ "beyond ±9007199254740991"
        assert message(%{n: value}, :map) =~ "Declare it as :string."
      end
    end

    test "a binary that is not text" do
      assert message(<<0xFF, 0xFE>>, :string) =~ "not valid UTF-8"
      assert message(%{<<0xFF>> => 1}, :map) =~ "not valid UTF-8"
    end

    test "a struct inside an untyped value says how to name its fields" do
      data = %{owner: %{__struct__: MyApp.User, password_hash: "SECRET"}}

      assert message(data, :map) == """
             gizzard GZ301: cannot send prop `items`.

               at:  items.owner
               got: a %MyApp.User{} struct inside a value typed :map

             Structs cross to the browser only when the declaration names their fields:

                 attr :items, %{owner: {MyApp.User, [:id, :name]}}
             """
    end

    test "the suggested type follows the path through lists and data keys" do
      owner = %{__struct__: MyApp.User}

      assert message([%{owner: owner}], :list) =~
               "attr :items, {:list, %{owner: {MyApp.User, [:id, :name]}}}"

      assert message(%{"Not a field" => owner}, :map) =~
               "attr :items, {:map, {MyApp.User, [:id, :name]}}"
    end

    test "a function inside an untyped value says where it is" do
      assert message(%{run: fn -> 1 end}, :map) == """
             gizzard GZ301: cannot send prop `items`.

               at:  items.run
               got: a function inside a value typed :map

             It takes maps, lists, strings, numbers, booleans and nil.
             """
    end

    test "a struct type with no field list says how to name its fields" do
      assert message(%Range{first: 1, last: 2, step: 1}, Range) == """
             gizzard GZ301: cannot send prop `items`.

               at:  items

             The type Range does not say which fields may be sent to the browser. Name them:

                 {Range, [:id, :name]}
             """
    end

    test "functions, pids, tuples and references raise" do
      for value <- [fn -> 1 end, self(), {1, 2}, make_ref()] do
        assert_raise EncodeError, fn -> Wire.encode!(value, :any, [:x]) end
        assert_raise EncodeError, fn -> Wire.encode!(%{a: [value]}, :map, [:x]) end
      end
    end
  end

  describe "what never leaves the server" do
    # Both properties draw from :rand, which ExUnit seeds: rerun a failure with `mix test --seed N`.
    test "only declared fields are sent, whatever else the value carries" do
      for _ <- 1..500 do
        type = random_type(3)
        {value, expected} = sample(type)

        encoded = Wire.encode!(value, type, [:prop])

        refute encoded =~ "SECRET", "leaked for #{inspect(type)}: #{inspect(value)}"
        assert JSON.decode!(encoded) == expected
      end
    end

    test "no error message prints what a struct holds" do
      account = %{__struct__: MyApp.Account, token: "SECRET"}
      scalars = [:string, :integer, :boolean, :float, :atom, Date, Decimal]
      containers = [:map, :list, :any, {:list, :string}, {:map, :integer}, %{token: :integer}]

      for type <- scalars ++ containers,
          value <- [account, [account], %{token: account}, {account}, %{account => 1}],
          # A shape may read the fields it names.
          not (is_map(type) and value == account) do
        refute message(value, type) =~ "SECRET"
      end
    end
  end

  defp random_type(0), do: Enum.random([:string, :integer, :boolean, :float, :atom, Date])

  defp random_type(depth) do
    case Enum.random([:list, :map, :nullable, :shape, :scalar]) do
      :list -> {:list, random_type(depth - 1)}
      :map -> {:map, random_type(depth - 1)}
      :nullable -> {:nullable, random_type(depth - 1)}
      :shape -> random_shape(depth)
      :scalar -> random_type(0)
    end
  end

  defp random_shape(depth) do
    for field <- Enum.take_random(~w(id name note owner qty)a, Enum.random(1..3)), into: %{} do
      {field, random_type(depth - 1)}
    end
  end

  # A value of the type, and what the browser must receive for it.
  defp sample(:string), do: twice("public <#{Enum.random(1..999)}> \"&\"")
  defp sample(:integer), do: twice(Enum.random(-@max_safe..@max_safe))
  defp sample(:boolean), do: twice(Enum.random([true, false]))
  defp sample(:float), do: twice(Enum.random(-99..99) / 4)
  defp sample(:atom), do: {:published, "published"}
  defp sample(Date), do: {~D[2026-12-24], "2026-12-24"}

  defp sample({:list, type}) do
    Enum.unzip(for _ <- 1..Enum.random(0..3)//1, do: sample(type))
  end

  defp sample({:map, type}) do
    pairs = for key <- Enum.take_random(~w(a b c)a, Enum.random(0..3)), do: {key, sample(type)}

    {Map.new(pairs, fn {key, {value, _}} -> {key, value} end),
     Map.new(pairs, fn {key, {_, expected}} -> {to_string(key), expected} end)}
  end

  defp sample({:nullable, type}), do: Enum.random([{nil, nil}, sample(type)])

  # Declared fields, plus fields that hold secrets, on a plain map or on a struct.
  defp sample(shape) do
    declared = for {field, type} <- shape, do: {field, sample(type)}
    secret = Enum.random(["SECRET", %{token: "SECRET"}, ["SECRET"]])

    undeclared =
      for field <- ~w(id name note owner qty password)a,
          not Map.has_key?(shape, field),
          Enum.random([true, false]),
          into: %{},
          do: {field, secret}

    value = Map.merge(undeclared, Map.new(declared, fn {field, {value, _}} -> {field, value} end))
    value = Enum.random([value, Map.put(value, :__struct__, MyApp.Record)])

    {value, Map.new(declared, fn {field, {_, expected}} -> {to_string(field), expected} end)}
  end

  defp twice(value), do: {value, value}
end
