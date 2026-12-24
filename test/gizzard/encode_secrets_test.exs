defmodule Gizzard.EncodeSecretsTest do
  # For random declarations over Ecto structs and Ash records, every field that the declaration does not name
  # holds a secret, as do `__meta__`, a forbidden field's `original_value` and a page's `rerun`. None of them
  # may appear in what `to_plain!/3` or `encode!/3` returns.
  #
  # Draws from :rand, which ExUnit seeds: rerun a failure with `mix test --seed N`.
  use ExUnit.Case, async: true

  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Address
  alias Gizzard.TestApp.Note
  alias Gizzard.TestApp.Org
  alias Gizzard.TestApp.Person
  alias Gizzard.TestApp.Profile
  alias Gizzard.TestApp.Session
  alias Gizzard.Wire

  @runs 400

  test "no secret leaves through an Ecto struct's field list" do
    check(fn -> ecto_account() end)
  end

  test "no secret leaves through an Ash record's field list" do
    check(fn -> ash_person() end)
  end

  test "no secret leaves through a bare Ash resource" do
    check(fn -> bare_person() end)
  end

  test "no secret leaves through a shape applied to a struct" do
    check(fn ->
      {type, value, expected} = ecto_account()
      {_module, selection} = type
      names = Enum.filter(selection, &(&1 in [:id, :name, :born_on]))
      shape = Map.new(names, &{&1, ecto_shape_type(&1)})

      {shape, value, Map.take(expected, Enum.map(names, &Atom.to_string/1))}
    end)
  end

  # Each declaration alone, in a list, and as the results of an offset or a keyset page.
  defp check(generate) do
    for _ <- 1..@runs do
      {type, value, expected} = wrap(generate.())
      plain = Wire.to_plain!(value, type, [:prop])
      encoded = Wire.encode!(value, type, [:prop])

      refute inspect(plain, limit: :infinity, printable_limit: :infinity) =~ "SECRET",
             "leaked for #{inspect(type)}"

      refute encoded =~ "SECRET", "leaked for #{inspect(type)}"
      assert JSON.decode!(encoded) == expected
    end
  end

  defp wrap({type, value, expected}) do
    case Enum.random([:alone, :list, :offset, :keyset]) do
      :alone ->
        {type, value, expected}

      :list ->
        {{:list, type}, [value, value], [expected, expected]}

      :offset ->
        page = %Ash.Page.Offset{
          results: [value],
          more?: true,
          count: 9,
          limit: 1,
          offset: 2,
          rerun: rerun()
        }

        {{:page, type}, page, page_expected(expected, %{"offset" => 2})}

      :keyset ->
        page = %Ash.Page.Keyset{
          results: [value],
          more?: true,
          count: 9,
          limit: 1,
          before: nil,
          after: "cursor",
          rerun: rerun()
        }

        {{:page, type}, page, page_expected(expected, %{"before" => nil, "after" => "cursor"})}
    end
  end

  defp page_expected(expected, cursors) do
    Map.merge(cursors, %{"results" => [expected], "hasMore" => true, "count" => 9, "limit" => 1})
  end

  defp rerun, do: {%{query: "SECRET"}, [actor: %{token: "SECRET"}]}

  defp secret do
    Enum.random([
      "SECRET",
      %{token: "SECRET"},
      ["SECRET"],
      %Ash.ForbiddenField{original_value: "SECRET"},
      {"SECRET", 1}
    ])
  end

  # A struct of `module` with a secret in every key.
  defp secretive(module) do
    empty = module.__struct__()

    empty
    |> Map.from_struct()
    |> Enum.reduce(empty, fn {key, _}, struct -> Map.put(struct, key, secret()) end)
  end

  # A random subset of the pool: the selection, the struct that holds it, and what the browser must get.
  defp select(module, pool) do
    chosen = Enum.take_random(pool, Enum.random(1..length(pool)))

    Enum.reduce(chosen, {[], secretive(module), %{}}, fn {name, make}, {selection, struct, out} ->
      {entry, value, expected} = make.()

      {[entry_of(name, entry) | selection], Map.put(struct, name, value),
       Map.put(out, Atom.to_string(name), expected)}
    end)
  end

  defp entry_of(name, nil), do: name
  defp entry_of(name, nested), do: {name, nested}

  defp leaf(value, expected \\ :same) do
    fn -> {nil, value, if(expected == :same, do: value, else: expected)} end
  end

  # A value that a field policy forbids: the browser gets null, whatever `original_value` holds.
  defp maybe_forbidden(make) do
    fn ->
      if Enum.random([true, false]),
        do: {nil, %Ash.ForbiddenField{original_value: "SECRET"}, nil},
        else: make.()
    end
  end

  defp one(module, pool) do
    fn ->
      {selection, struct, expected} = select(module, pool)
      {selection, struct, expected}
    end
  end

  defp many(module, pool) do
    fn ->
      {selection, struct, expected} = select(module, pool)
      {selection, [struct, struct], [expected, expected]}
    end
  end

  defp ecto_account do
    name = {:name, leaf("Ann")}

    pool = [
      {:id, leaf(1)},
      name,
      {:balance, leaf(Decimal.new("1.5"), "1.5")},
      {:born_on, leaf(~D[2000-01-02], "2000-01-02")},
      {:role, leaf(:admin, "admin")},
      {:scores, leaf([1, 2])},
      {:org, one(Org, [name, {:members, many(Account, [name])}])},
      {:sessions, many(Session, [{:agent, leaf("curl")}, {:account, one(Account, [name])}])},
      {:colleagues, many(Account, [name])},
      {:profile, one(Profile, [{:bio, leaf("hi")}])}
    ]

    {selection, value, expected} = select(Account, pool)
    {{Account, selection}, value, expected}
  end

  defp ecto_shape_type(:id), do: :integer
  defp ecto_shape_type(:name), do: :string
  defp ecto_shape_type(:born_on), do: Date

  defp address_pool do
    [{:city, leaf("Oslo")}, {:street, maybe_forbidden(leaf("Main"))}]
  end

  defp ash_person do
    pool = [
      {:name, leaf("Ann")},
      {:salary, maybe_forbidden(leaf("100"))},
      {:greeting, leaf("Hi Ann")},
      {:note_count, leaf(2)},
      {:notes, many(Note, [{:text, leaf("hi")}, {:shout, leaf("hi!")}])},
      {:address, one(Address, address_pool())}
    ]

    {selection, value, expected} = select(Person, pool)
    {{Person, selection}, value, expected}
  end

  # A bare resource names its public attributes, and its embedded resource's, and nothing else.
  defp bare_person do
    address =
      struct(secretive(Address),
        city: "Oslo",
        street: %Ash.ForbiddenField{original_value: "SECRET"}
      )

    value =
      struct(secretive(Person),
        id: "p1",
        name: "Ann",
        salary: %Ash.ForbiddenField{original_value: "SECRET"},
        address: address
      )

    expected = %{
      "id" => "p1",
      "name" => "Ann",
      "salary" => nil,
      "address" => %{"city" => "Oslo", "street" => nil}
    }

    {Person, value, expected}
  end
end
