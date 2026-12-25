defmodule Gizzard.EventsSecretsTest do
  # A refused push or reply reaches the log as a message and a stacktrace, whose first entry can hold the
  # arguments of the call that failed: the payload, and the socket with all its assigns. Neither may be printed.
  #
  # Draws from :rand, which ExUnit seeds: rerun a failure with `mix test --seed N`.
  use ExUnit.Case, async: false

  alias Gizzard.EncodeError
  alias Gizzard.TestApp.Account
  alias Gizzard.TestApp.Compile
  alias Phoenix.LiveView.Socket
  alias Phoenix.LiveView.Utils

  @runs 3_000

  setup_all do
    source = """
    defmodule NS do
      use Gizzard

      push :highlight, %{id: :string}
      push :rename, %{id: :string, item: %{name: :string, qty: :integer}}
      push :prices, %{prices: {:map, %{amount: :string}}}

      push :mixed, %{
        at: Date,
        kind: :atom,
        tags: {:list, :string},
        owner: {Gizzard.TestApp.Account, [:name]},
        data: :any
      }

      event :remove, %{id: :string}
      event :set_qty, %{qty: :integer}, reply: %{qty: :integer}
      event :find, %{}, reply: %{email: {:nullable, :string}, item: %{name: :string}}
      solid :cart
    end
    """

    %{islands: Compile.load!([{"assets/solid/Cart.tsx", ""}, {"lib/islands.ex", source}])}
  end

  defp socket do
    %Socket{assigns: %{__changed__: %{}, current_user: %Account{scores: ["SECRET"]}, t: "SECRET"}}
  end

  # What a log line and an error page print of a refused call. `apply` keeps the compiler from warning of it.
  defp refused(module, function, arguments) do
    apply(module, function, arguments)
    flunk("#{function} accepted #{inspect(arguments)}")
  rescue
    error in [EncodeError, FunctionClauseError, ArgumentError, Protocol.UndefinedError] ->
      printed(error, __STACKTRACE__)
  end

  defp printed(error, stacktrace) do
    {blamed, blamed_stacktrace} = Exception.blame(:error, error, stacktrace)

    Enum.join(
      [
        Exception.message(error),
        Exception.format(:error, error, stacktrace),
        Exception.format(:error, blamed, blamed_stacktrace)
      ],
      "\n"
    )
  end

  # Without the stacktrace and what `Compile` calls the module.
  defp message(module, function, arguments) do
    error = assert_raise EncodeError, fn -> apply(module, function, arguments) end
    error |> Exception.message() |> String.replace(~r"tmp/compiled/\w+/", "")
  end

  describe "a refused call prints neither the payload nor the socket" do
    test "for a payload of the wrong type, a missing or extra key or a struct", %{
      islands: islands
    } do
      for payload <- [
            %{id: %Account{scores: ["SECRET"]}},
            %{id: %Ash.CiString{string: {"SECRET"}}},
            %{id: "SECRET", token: "SECRET"},
            Ash.CiString.new("SECRET"),
            %{id: {"SECRET"}},
            %{token: "SECRET"},
            %Account{scores: ["SECRET"]},
            "SECRET",
            ["SECRET"]
          ] do
        text = refused(islands, :push_cart, [socket(), "cart", :highlight, payload])
        refute text =~ "SECRET"
        assert text =~ ~s|push_cart(socket, "cart", :highlight, payload)|
      end

      text = refused(islands, :reply_cart, [socket(), :set_qty, %{qty: "SECRET"}])
      refute text =~ "SECRET"
      assert text =~ "reply_cart(socket, :set_qty, payload)"
      assert text =~ "at:       payload.qty"
      assert text =~ "got:      a string of 6 bytes"
    end

    test "for an unknown name", %{islands: islands} do
      payload = %{id: "SECRET"}

      assert message(islands, :push_cart, [socket(), "cart", :highlihgt, payload]) == """
             gizzard GZ301: push_cart(socket, "cart", :highlihgt, payload) cannot send its payload.

               at:       name
               expected: a declared push, one of :highlight, :mixed, :prices, :rename
               got:      :highlihgt

             The island is declared at lib/islands.ex:19.
             """

      assert message(islands, :push_cart, [socket(), "cart", "SECRET", payload]) =~ """
             push_cart(socket, "cart", name, payload) cannot send its payload.

               at:       name
               expected: a declared push, one of :highlight, :mixed, :prices, :rename
               got:      a string of 6 bytes
             """

      # An event without a reply is not one that can be replied to.
      for name <- [:remove, :nope, {"SECRET"}] do
        text = refused(islands, :reply_cart, [socket(), name, %{qty: "SECRET"}])
        refute text =~ "SECRET"
        assert text =~ "expected: a declared event with a reply, one of :find, :set_qty"
      end

      refute refused(islands, :push_cart, [socket(), "cart", :nope, payload]) =~ "SECRET"
    end

    test "for an id that is not a string", %{islands: islands} do
      for {id, written, got} <- [
            {:cart, ":cart", ":cart"},
            {nil, "nil", "nil"},
            {%Account{scores: ["SECRET"]}, "id", "a %Gizzard.TestApp.Account{} struct"},
            {<<"SECRET", 255>>, "id", "a binary of 7 bytes"}
          ] do
        text = refused(islands, :push_cart, [socket(), id, :highlight, %{id: "SECRET"}])
        refute text =~ "SECRET"

        assert text =~ """
               push_cart(socket, #{written}, :highlight, payload) cannot send its payload.

                 at:       id
                 expected: the DOM id of the island, a string
                 got:      #{got}
               """
      end
    end

    test "for a socket that is not a socket", %{islands: islands} do
      for {socket, got} <- [
            {socket().assigns, "a map"},
            {{:noreply, socket()}, "a tuple"},
            {%Account{scores: ["SECRET"]}, "a %Gizzard.TestApp.Account{} struct"}
          ],
          {function, arguments} <- [
            push_cart: [socket, "cart", :highlight, %{id: "SECRET"}],
            reply_cart: [socket, :set_qty, %{qty: 1}]
          ] do
        text = refused(islands, function, arguments)
        refute text =~ "SECRET"
        assert text =~ "at:       socket\n  expected: a %Phoenix.LiveView.Socket{} struct"
        assert text =~ "got:      #{got}"
      end
    end

    test "for a map key that is not a name", %{islands: islands} do
      for key <- [{"SECRET", 1}, ["SECRET"], %{t: "SECRET"}, %Account{scores: ["SECRET"]}] do
        payload = %{prices: %{key => %{amount: "x", extra: 1}}}
        text = refused(islands, :push_cart, [socket(), "cart", :prices, payload])

        refute text =~ "SECRET"
        assert text =~ "at:       payload.prices"
        assert text =~ "expected: a string, atom or integer key"
      end
    end

    test "for random calls with a secret everywhere", %{islands: islands} do
      outcomes =
        for _ <- 1..@runs do
          {function, arguments} = call()

          try do
            apply(islands, function, arguments)
            :sent
          rescue
            error ->
              text = printed(error, __STACKTRACE__)

              refute text =~ "SECRET",
                     "#{function} printed its arguments:\n#{String.slice(text, 0, 2000)}"

              assert is_struct(error, EncodeError)
              :raised
          end
        end

      assert Enum.count(outcomes, &(&1 == :raised)) > div(@runs, 2)
      assert :sent in outcomes
    end
  end

  test "a case-insensitive string is sent as a string, as in a prop", %{islands: islands} do
    email = Ash.CiString.new("Ann@Example.com")

    socket = islands.push_cart(socket(), "cart", :highlight, %{id: email})

    assert [["gz:cart", %{name: "highlight", payload: %{"id" => "Ann@Example.com"}}]] =
             Utils.get_push_events(socket)

    assert {:reply, %{"email" => "Ann@Example.com", "item" => %{"name" => "Ann@Example.com"}}, _} =
             islands.reply_cart(socket(), :find, %{email: email, item: %{name: email}})
  end

  test "a field that a policy hides is sent as null, as in a prop", %{islands: islands} do
    hidden = %Ash.ForbiddenField{field: :email, type: :attribute, original_value: "SECRET"}

    assert {:reply, %{"email" => nil, "item" => %{"name" => nil}}, _} =
             islands.reply_cart(socket(), :find, %{email: hidden, item: %{name: hidden}})
  end

  # Mostly a payload that fits, with something wrong in it or around it.
  defp call do
    socket = if rarely(), do: Enum.random([secret(), socket().assigns]), else: socket()

    if Enum.random([true, false]) do
      {name, payload} = Enum.random(pushes())
      id = if rarely(), do: Enum.random([:cart, nil, {"SECRET"}, %{id: "SECRET"}]), else: "cart"
      name = if rarely(), do: Enum.random([:nope, "SECRET", secret()]), else: name
      {:push_cart, [socket, id, name, spoil(payload)]}
    else
      {name, payload} = Enum.random(replies())
      name = if rarely(), do: Enum.random([:remove, "SECRET", secret()]), else: name
      {:reply_cart, [socket, name, spoil(payload)]}
    end
  end

  defp pushes do
    [
      highlight: %{id: "SECRET"},
      rename: %{id: "SECRET", item: %{name: "SECRET", qty: 1}},
      prices: %{prices: %{"tea" => %{amount: "SECRET"}}},
      mixed: %{
        at: ~D[2026-01-01],
        kind: :a,
        tags: ["SECRET"],
        owner: %Account{name: "SECRET", scores: ["SECRET"]},
        data: %{note: ["SECRET"]}
      }
    ]
  end

  defp replies, do: [set_qty: %{qty: 1}, find: %{email: "SECRET", item: %{name: "SECRET"}}]

  # Replaces, removes or adds something at a random depth.
  defp spoil(value) when is_non_struct_map(value) and value != %{} do
    key = value |> Map.keys() |> Enum.random()

    case Enum.random(1..8) do
      1 -> value
      2 -> Map.delete(value, key)
      3 -> Map.put(value, Enum.random([:extra, "extra", {"SECRET", 1}, ["SECRET"]]), "SECRET")
      4 -> Map.put(value, :__struct__, Enum.random([Account, URI, Date, Ash.CiString]))
      5 -> secret()
      _ -> Map.update!(value, key, &spoil/1)
    end
  end

  defp spoil(_value), do: secret()

  defp secret do
    Enum.random([
      "SECRET",
      ["SECRET"],
      ["SECRET" | "SECRET"],
      {"SECRET"},
      %{token: "SECRET"},
      %{{"SECRET", 1} => "SECRET"},
      <<"SECRET", 255>>,
      Ash.CiString.new("SECRET"),
      %Ash.CiString{string: {"SECRET"}},
      %Account{name: "SECRET", scores: ["SECRET"]},
      %URI{scheme: "https", userinfo: "SECRET", path: "relative"},
      %Date{year: "SECRET", month: 1, day: 1},
      fn -> "SECRET" end
    ])
  end

  defp rarely, do: Enum.random(1..8) == 1
end
