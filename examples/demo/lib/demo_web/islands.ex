# region: module
defmodule DemoWeb.Islands do
  @moduledoc "The islands of this application: SolidJS components in `assets/solid/`."
  use Gizzard

  # endregion

  alias Demo.Shop.LineItem

  # region: module
  # region: hello
  @doc "A greeting with a button. Renders assets/solid/Hello.tsx."
  attr :name, :string, required: true
  solid :hello
  # endregion
  # endregion

  # region: nav
  @doc "The links between the pages. Renders assets/solid/NavBar.tsx."
  attr :current, :string, required: true
  solid :nav_bar
  # endregion

  # region: cart
  @doc "The shopping cart. Renders assets/solid/Cart.tsx."
  attr :items, {:list, {LineItem, [:id, :name, :qty, :price]}}, required: true
  attr :currency, :string, values: ~w(USD CAD), default: "USD"
  event :remove, %{id: :string}
  event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
  push :highlight, %{id: :string}
  solid :cart
  # endregion

  # region: feed
  @doc "The activity feed. Renders assets/solid/Feed.tsx."
  attr :activity, {:stream, %{id: :string, text: :string}}, required: true
  solid :feed
  # endregion

  # region: panel
  @doc "A panel that folds. Renders assets/solid/Panel.tsx."
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :footer
  solid :panel
  # endregion

  # region: signup
  # A field typed {:write_only, type} is submitted and never sent back to the browser.
  @signup %{email: :string, password: {:write_only, :string}, guests: {:list, %{name: :string}}}

  @doc "A signup form, for an Ecto changeset or an AshPhoenix form. Renders assets/solid/Signup.tsx."
  attr :form, {:form, @signup}, required: true
  attr :photos, :upload, required: true
  event :cancel, %{ref: :string}
  solid :signup
  # endregion

  @doc "The hall of the box office. Renders assets/solid/SeatMap.tsx."
  attr :sections,
       {:list,
        %{
          id: :string,
          name: :string,
          price: :integer,
          rise: :float,
          rake: :float,
          rows: {:list, %{label: :string, xy: {:list, :float}}}
        }},
       required: true

  attr :taken, {:stream, %{id: :string, sold: :boolean}}, required: true
  attr :mine, {:list, :string}, required: true
  attr :seconds_left, :integer
  attr :max_seats, :integer, required: true
  event :hold, %{seats: {:list, :string}, rival: :boolean}, reply: %{taken: {:list, :string}}
  event :best, %{count: :integer}, reply: %{seats: {:list, :string}}
  event :release, %{seats: {:list, :string}}
  slot :checkout, required: true
  solid :seat_map

  @doc "The board of a team. Renders assets/solid/Board.tsx."
  attr :columns, {:list, %{id: :string, name: :string}}, required: true
  attr :people, {:list, %{id: :string, name: :string}}, required: true

  attr :cards,
       {:stream,
        %{
          id: :string,
          title: :string,
          label: :string,
          owner: {:nullable, :string},
          column: :string,
          rank: :float,
          comments: :integer
        }},
       required: true

  # The card of the URL, or `nil`.
  attr :opened, :string
  # How many changes of this visitor the server has taken.
  attr :saved, :integer, required: true

  event :place,
        %{places: {:list, %{id: :string, column: :string, rank: :float}}, refuse: :boolean},
        reply: %{ok: :boolean}

  event :add, %{id: :string, title: :string, column: :string, rank: :float},
    reply: %{ok: :boolean}

  event :point, %{
    card: {:nullable, :string},
    column: :string,
    x: :float,
    y: :float,
    holding: {:list, :string}
  }

  push :cursor, %{
    who: :string,
    name: :string,
    color: :integer,
    card: {:nullable, :string},
    column: :string,
    x: :float,
    y: :float,
    holding: {:list, :string},
    ms: :integer
  }

  slot :details, required: true
  solid :board

  @top %{id: :string, name: :string, work: :integer, memory: :integer, queue: :integer}

  @doc "The running system over time. Renders assets/solid/Beam.tsx."
  attr :facts, %{schedulers: :integer, otp: :string, elixir: :string}, required: true

  # What was measured before the visitor came. `last` is the number of the last sample, and `nil` is a gap.
  attr :history, %{last: :integer, samples: {:list, {:nullable, {:list, :integer}}}},
    required: true

  attr :top, {:list, @top}, required: true
  attr :running, :string
  attr :started, :integer, required: true
  attr :selected, :string
  event :start, %{kind: :string}, reply: %{ok: :boolean}
  event :select, %{id: {:nullable, :string}}
  push :sample, %{n: :integer, values: {:list, :integer}}
  push :top, %{n: :integer, rows: {:list, @top}}
  slot :process, required: true
  solid :beam

  @doc "Switches between the two versions of a page and measures them. Renders assets/solid/Lab.tsx."
  attr :path, :string, required: true
  attr :version, :string, values: ~w(gizzard liveview), required: true
  slot :inner_block, required: true
  solid :lab

  # region: module
end

# endregion
