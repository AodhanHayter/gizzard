defmodule Gizzard.EncodeErrorSecretsTest do
  # What encoding raises reaches the log and the error page, as its message and as its stacktrace, whose first
  # entry can hold the arguments of the call that failed. Neither may print what a struct holds.
  #
  # Draws from :rand, which ExUnit seeds: rerun a failure with `mix test --seed N`.
  use ExUnit.Case, async: true

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Address
  alias Gizzard.TestApp.Note
  alias Gizzard.TestApp.Org
  alias Gizzard.TestApp.Person
  alias Gizzard.TestApp.Profile
  alias Gizzard.TestApp.Session
  alias Gizzard.TestApp.Ticket
  alias Gizzard.Wire
  alias Phoenix.LiveView.AsyncResult

  defmodule Money do
    defstruct [:cents, :note]
  end

  defmodule MoneyType do
    @behaviour Gizzard.Type

    @impl true
    def encode(%Money{cents: cents}), do: Integer.to_string(cents)

    @impl true
    def typescript, do: "string"
  end

  defmodule FetchType do
    @behaviour Gizzard.Type

    @impl true
    def encode(value), do: Map.fetch!(value, :missing)

    @impl true
    def typescript, do: "string"
  end

  defmodule MatchType do
    @behaviour Gizzard.Type

    @impl true
    def encode(value) do
      {:ok, plain} = value
      plain
    end

    @impl true
    def typescript, do: "string"
  end

  @runs 5_000

  @schemas [Account, Org, Session, Profile, Person, Address, Note, Ticket, Money]
  @library [
    Date,
    Time,
    DateTime,
    NaiveDateTime,
    Decimal,
    URI,
    Ash.CiString,
    Ash.Union,
    Ash.NotLoaded,
    Ecto.Association.NotLoaded,
    Ash.Page.Offset,
    Ash.Page.Keyset,
    AsyncResult
  ]

  # What a log line and an error page print of a failure, or nil if the value was sent.
  defp printed(value, type) do
    Wire.encode!(value, type, [:prop])
    nil
  rescue
    error in EncodeError ->
      Exception.message(error) <> "\n" <> Exception.format(:error, error, __STACKTRACE__)
  end

  test "a struct built before its module gained the field" do
    for {value, type} <- [
          {Map.delete(%Account{scores: ["SECRET"]}, :name), {Account, [:name]}},
          {Map.delete(%Person{id: "p1", internal_note: "SECRET"}, :name), Person},
          {Map.delete(%Account{scores: ["SECRET"]}, :name), %{name: :string}}
        ] do
      text = printed(value, type)

      refute text =~ "SECRET"
      assert text =~ "at:       prop.name"
      assert text =~ "struct without the key :name"
    end
  end

  test "a custom type given a struct it has no clause for, or that fails inside" do
    for type <- [MoneyType, FetchType, MatchType],
        value <- [%Account{scores: ["SECRET"]}, %Money{cents: "SECRET"}] do
      text = printed([value], {:list, type})

      refute text =~ "SECRET"
      assert text =~ "at:       prop[0]"
      assert text =~ "expected: a value that #{inspect(type)}.encode/1 takes"
      assert text =~ "got:      a %#{inspect(value.__struct__)}{} struct, for which it raised"
      # The line of the application's own code that failed is still there.
      assert text =~ ~r"test/gizzard/encode_error_secrets_test.exs:\d+: #{inspect(type)}.encode/1"
    end
  end

  test "a struct that its own module cannot print" do
    uri = %URI{scheme: "https", userinfo: "SECRET", host: "example.com", path: "relative"}

    text = printed(uri, URI)
    refute text =~ "SECRET"
    assert text =~ "got:      a %URI{} struct, for which it raised ArgumentError"

    refute printed(%Date{year: "SECRET", month: 1, day: 1}, Date) =~ "SECRET"
    refute printed(%Decimal{coef: "SECRET"}, Decimal) =~ "SECRET"
  end

  test "an improper list" do
    for type <- [:list, :any, {:list, :integer}] do
      text = printed([1 | %Account{scores: ["SECRET"]}], type)

      refute text =~ "SECRET"
      assert text =~ "an improper list"
    end
  end

  test "random structs with a secret in every field, under random declarations" do
    outcomes =
      for _ <- 1..@runs do
        {value, type} = {value(3), type(3)}
        text = printed(value, type)

        refute text && text =~ "SECRET",
               "#{inspect(type)} printed the contents of its value:\n#{text}"

        if text, do: :raised, else: :sent
      end

    assert Enum.count(outcomes, &(&1 == :raised)) > div(@runs, 2)
  end

  # A secret, or a struct that holds one in every field, some without a field that their module has, some in
  # containers.
  defp value(0), do: Enum.random(["SECRET", ["SECRET"], %{token: "SECRET"}, {"SECRET"}, nil, 1])

  defp value(depth) do
    case Enum.random([:struct, :struct, :struct, :list, :improper, :map, :tuple, :leaf]) do
      :struct -> secretive(Enum.random(@schemas ++ @library), depth)
      :list -> [value(depth - 1)]
      :improper -> [1 | value(depth - 1)]
      :map -> %{name(Enum.random(@schemas)) => value(depth - 1)}
      :tuple -> {value(depth - 1)}
      :leaf -> value(0)
    end
  end

  defp secretive(module, depth) do
    struct =
      module.__struct__()
      |> Map.from_struct()
      |> Map.new(fn {key, _} -> {key, Enum.random(["SECRET", value(depth - 1)])} end)
      |> Map.put(:__struct__, module)

    if Enum.random(1..4) == 1, do: Map.delete(struct, name(module)), else: struct
  end

  defp type(0) do
    Enum.random(
      [:string, :boolean, :integer, :float, :atom, :map, :list, :any] ++
        [Date, Time, DateTime, NaiveDateTime, Decimal, URI] ++
        [MoneyType, FetchType, MatchType, Person, Address, Note, Ticket, Account, Money]
    )
  end

  defp type(depth) do
    inner = type(depth - 1)

    case Enum.random([:select, :select, :shape, :wrapper, :union, :values, :leaf]) do
      :select -> {Enum.random(@schemas), names()}
      :shape -> Map.new(names(), &{&1, type(depth - 1)})
      :wrapper -> {Enum.random([:list, :map, :nullable, :optional, :page, :async]), inner}
      :union -> {:union, %{link: inner, count: inner}}
      :values -> {:values, :string, ["a", :b]}
      :leaf -> type(0)
    end
  end

  # Of any module, so that a declaration may also name what the struct does not have.
  defp names, do: for(_ <- 1..Enum.random(1..2), do: name(Enum.random(@schemas ++ @library)))

  defp name(module) do
    module.__struct__() |> Map.from_struct() |> Map.keys() |> Enum.random()
  end
end
