defmodule Gizzard.TestApp.EveryType do
  @moduledoc false
  # One island with a prop of every type, compiled outside the test application so that it is not part of its
  # generated file.

  alias Gizzard.TestApp.Compile

  @source ~S'''
  defmodule NS.Money do
    @behaviour Gizzard.Type

    @impl true
    def encode(value), do: value

    @impl true
    def typescript, do: "{ readonly amount: number }"
  end

  defmodule NS.Line do
    defstruct [:sku, :qty]
  end

  defmodule NS do
    use Gizzard

    @doc """
    Every type. A comment cannot end early: */ is escaped.

    It has two paragraphs.
    """
    attr :text, :string, required: true, doc: "Plain text."
    attr :whole, :integer, required: true
    attr :ratio, :float, required: true
    attr :flag, :boolean, required: true
    attr :word, :atom, required: true
    attr :currency, :string, values: ~w(EUR USD), default: "EUR"
    attr :level, :integer, values: [1, 2], required: true

    attr :state, :atom,
      values: [:waiting_for_the_customer, :waiting_for_the_warehouse, :sent_to_the_customer, :lost],
      required: true

    attr :date, Date, required: true
    attr :time, Time, required: true
    attr :at, DateTime, required: true
    attr :local, NaiveDateTime, required: true
    attr :amount, Decimal, required: true
    attr :link, URI, required: true
    attr :data, :map, required: true
    attr :entries, :list, required: true
    attr :anything, :any, required: true
    attr :maybe, {:nullable, :string}, required: true
    attr :left_out, :string
    attr :tags, {:list, :string}, required: true
    attr :counts, {:map, :integer}, required: true
    attr :nested, %{"with space": :string, lines: {:list, %{n: :integer}}}, required: true
    attr :line, {NS.Line, [:sku, :qty]}, required: true

    attr :account,
         {Gizzard.TestApp.Account,
          [:id, :balance, :role, :scores, org: [:name], sessions: [:agent], profile: [:bio]]},
         required: true

    attr :person, Gizzard.TestApp.Person, required: true

    attr :people,
         {:list, {Gizzard.TestApp.Person, [:name, :greeting, :note_count, notes: [:shout]]}},
         required: true

    attr :note, Gizzard.TestApp.Note, required: true
    attr :page, {:page, {Gizzard.TestApp.Person, [:name]}}, required: true
    attr :later, {:async, {:list, :integer}}, required: true
    attr :price, NS.Money, required: true
    attr :rows, {:list, %{sku: :string}}, key: :sku, required: true
    attr :feed, {:stream, %{id: :string, text: :string}}, required: true

    attr :form,
         {:form,
          %{
            email: :string,
            express: :boolean,
            password: {:write_only, :string},
            tags: {:list, :string},
            address: %{city: {:nullable, :string}},
            lines: {:list, %{name: :string, qty: :integer}}
          }},
         required: true

    attr :photos, :upload, required: true
    attr :close, Phoenix.LiveView.JS, required: true
    attr :open, Phoenix.LiveView.JS

    event :remove, %{id: :string}
    event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer, at: DateTime}
    event :refresh, %{}, required: false

    event :pick, %{person: {Gizzard.TestApp.Person, [:name]}},
      reply: %{seen: {:page, {Gizzard.TestApp.Person, [:name]}}}

    push :highlight, %{id: :string}
    push :moved, %{rows: {:list, %{sku: :string, at: {:nullable, Date}}}}
    solid :everything, from: "shop/Everything.tsx"

    solid :nothing
  end
  '''

  @doc "The declaration module and the files that stand for its components."
  def load! do
    Compile.load!([
      {"assets/solid/shop/Everything.tsx", ""},
      {"assets/solid/Nothing.tsx", ""},
      {"lib/islands.ex", @source}
    ])
  end
end
