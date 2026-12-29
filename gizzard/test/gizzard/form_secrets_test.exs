defmodule Gizzard.FormSecretsTest do
  # For random form shapes over Ecto changesets and AshPhoenix forms, every place that the shape does not name
  # holds a secret: fields of the data, of a changeset's `data` and of the Ash source, unused params, errors on
  # undeclared fields, the variables of every error, and the actor. None may appear in the prop, or in what an
  # island renders.
  #
  # Draws from :rand, which ExUnit seeds: rerun a failure with `mix test --seed N`.
  use ExUnit.Case, async: true

  import Phoenix.LiveViewTest

  alias Gizzard.TestApp.Checkout
  alias Gizzard.TestApp.Compile
  alias Gizzard.TestApp.Purchase
  alias Gizzard.Wire

  @runs 100

  @fields [:email, :note, :count, :due, :express, :size, :country, :tags]

  @types %{
    email: :string,
    note: :string,
    count: :integer,
    due: Date,
    express: :boolean,
    size: :string,
    country: :string,
    tags: {:list, :string}
  }

  defp some(list), do: Enum.filter(list, fn _ -> :rand.uniform(2) == 1 end)

  defp shape do
    fields = Map.new(some(@fields), &{&1, @types[&1]})
    nested = [address: %{city: :string}, lines: {:list, %{name: :string, qty: :integer}}]
    Map.merge(fields, Map.new(some(nested)))
  end

  # A text where the shape does not name the field, and a harmless value where it does.
  defp text(shape, name), do: if(Map.has_key?(shape, name), do: "ok", else: "SECRET-#{name}")

  defp checkout(shape) do
    %Checkout{
      id: 7,
      email: text(shape, :email),
      note: text(shape, :note),
      size: text(shape, :size),
      country: text(shape, :country),
      tags: if(shape[:tags], do: ["ok"], else: ["SECRET-tags"]),
      internal: "SECRET-internal",
      password: "SECRET-password",
      password_hash: "SECRET-hash",
      address: %Checkout.Address{id: 9, city: text(shape, :address), internal: "SECRET-address"},
      lines: [
        %Checkout.Line{id: 1, name: text(shape, :lines), position: 0, internal: "SECRET-line"}
      ]
    }
    |> Ecto.put_meta(state: :loaded)
  end

  defp ecto_form(shape) do
    changeset =
      shape
      |> checkout()
      |> Checkout.changeset(%{"internal" => "SECRET-param", "unknown" => "SECRET-param"})
      |> Ecto.Changeset.add_error(:internal, "SECRET-message", secret: "SECRET-variable")

    # A declared field with an error, shown because it was used, whose variables hold a secret.
    changeset =
      if shape[:email] do
        changeset
        |> Map.update!(:params, &Map.put(&1, "email", "ok"))
        |> Ecto.Changeset.add_error(:email, "is odd", secret: "SECRET-variable")
      else
        changeset
      end

    %{changeset | action: :validate} |> Phoenix.Component.to_form(as: "f") |> with_hidden()
  end

  # An application can add hidden fields of its own to a form.
  defp with_hidden(form), do: %{form | hidden: form.hidden ++ [token: "SECRET-hidden"]}

  defp map_form(shape) do
    params = %{
      "email" => text(shape, :email),
      "note" => text(shape, :note),
      "lines" => %{"0" => %{"name" => text(shape, :lines), "internal" => "SECRET-line"}},
      "unknown" => "SECRET-param"
    }

    params |> Phoenix.Component.to_form(as: "f") |> with_hidden()
  end

  defp ash_form(shape) do
    record =
      Ash.create!(
        Purchase,
        %{
          email: "a@SECRET-email",
          note: "SECRET-note",
          size: "SECRET-size",
          country: "SECRET-country",
          tags: ["SECRET-tags"],
          count: 3,
          internal: "SECRET-internal",
          password_hash: "SECRET-hash",
          address: %{city: "SECRET-city", internal: "SECRET-address"},
          lines: [%{name: "SECRET-line", internal: "SECRET-line-internal"}]
        }
      )

    # What the shape names is made harmless, so that only undeclared places hold a secret.
    harmless =
      for {name, value} <- [
            email: "a@ok",
            note: "ok",
            size: "ok",
            country: "ok",
            tags: ["ok"],
            address: %{city: "ok"},
            lines: [%{name: "ok"}]
          ],
          Map.has_key?(shape, name),
          into: %{},
          do: {name, value}

    record = Ash.update!(record, harmless)

    record
    |> AshPhoenix.Form.for_update(:update,
      forms: [auto?: true],
      as: "f",
      actor: %{token: "SECRET-actor"},
      context: %{token: "SECRET-context"}
    )
    |> AshPhoenix.Form.validate(%{"email" => if(shape[:email], do: "nope", else: record.email)})
    |> Phoenix.Component.to_form()
    |> with_hidden()
  end

  test "no undeclared value of a map is sent" do
    check(&map_form/1)
  end

  test "no undeclared value of an Ecto changeset is sent" do
    check(&ecto_form/1)
  end

  test "no undeclared value of an AshPhoenix form is sent" do
    check(&ash_form/1)
  end

  defp check(build) do
    for _ <- 1..@runs do
      shape = shape()
      form = build.(shape)
      encoded = Wire.encode!(form, {:form, shape}, [:form])

      refute encoded =~ "SECRET", "leaked for #{inspect(shape)}: #{encoded}"
      assert %{"fields" => fields} = JSON.decode!(encoded)
      assert map_size(fields) == Enum.count(Map.keys(shape), &(&1 in @fields))
    end
  end

  test "nothing that an island with a form renders holds an undeclared value" do
    namespace =
      Compile.load!([
        {"assets/solid/Checkout.tsx", ""},
        {"lib/islands.ex",
         """
         defmodule NS.Islands do
           use Gizzard

           attr :form, {:form, %{email: :string, lines: {:list, %{name: :string}}}}, required: true
           solid :checkout
         end
         """}
      ])

    islands = Module.concat(namespace, Islands)

    for build <- [&map_form/1, &ecto_form/1, &ash_form/1] do
      form = build.(%{email: :string, lines: :declared})

      html =
        render_component(Function.capture(islands, :checkout, 1),
          form: form,
          "phx-change": "validate",
          "phx-submit": "save"
        )

      assert html =~ "data-p-form"
      refute html =~ "SECRET"
    end
  end
end
