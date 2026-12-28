defmodule Demo.Tickets.Venue do
  @moduledoc """
  A concert hall with about 2,000 seats, in rows that curve around the stage.

  Positions are in plan units, 20 to a metre. `rise` and `rake` are the height of a section's first row and what each
  row behind it adds, in metres: the browser draws the view from a seat with them.
  """

  @width 1120
  @height 700
  @center {560.0, 40.0}
  @pitch 11.4
  @half_span 60 * :math.pi() / 180
  # Where the two aisles leave the middle, and half the width of one.
  @aisle 21 * :math.pi() / 180
  @aisle_width 9.0

  @plan [
    %{
      id: "F",
      name: "Front stalls",
      price: 95,
      rows: ~w(A B C D E),
      radius: 190,
      rise: 0.0,
      rake: 0.1
    },
    %{
      id: "S",
      name: "Stalls",
      price: 72,
      rows: ~w(F G H J K L M N),
      radius: 268,
      rise: 0.6,
      rake: 0.16
    },
    %{
      id: "C",
      name: "Circle",
      price: 54,
      rows: ~w(A B C D E F G),
      radius: 418,
      rise: 5.0,
      rake: 0.35
    },
    %{
      id: "B",
      name: "Balcony",
      price: 32,
      rows: ~w(A B C D E F G),
      radius: 546,
      rise: 10.0,
      rake: 0.45
    }
  ]

  row = fn label, radius ->
    {cx, cy} = @center
    count = trunc(2 * @half_span * radius / @pitch)
    step = 2 * @half_span / (count - 1)

    xy =
      for index <- 0..(count - 1),
          angle = @half_span - index * step,
          abs(abs(angle) - @aisle) * radius > @aisle_width,
          position <- [cx - :math.sin(angle) * radius, cy + :math.cos(angle) * radius],
          do: Float.round(position, 1)

    %{label: label, xy: xy}
  end

  @sections for section <- @plan,
                do: %{
                  section
                  | rows:
                      for(
                        {label, index} <- Enum.with_index(section.rows),
                        do: row.(label, section.radius + index * 14)
                      )
                }

  @seats for section <- @sections,
             row <- section.rows,
             {[x, y], index} <- row.xy |> Enum.chunk_every(2) |> Enum.with_index(1),
             do: %{
               id: "#{section.id}-#{row.label}-#{index}",
               section: section.id,
               name: "#{section.name}, row #{row.label}, seat #{index}",
               price: section.price,
               x: x,
               y: y
             }

  @by_id Map.new(@seats, &{&1.id, &1})

  def width, do: @width
  def height, do: @height

  @doc "The sections with their rows. `xy` holds x and y of seat 1, then of seat 2, and so on."
  def sections, do: @sections

  def seats, do: @seats

  @doc "The seat with this id, or `nil`: ids come from the browser."
  def seat(id), do: @by_id[id]

  def total(ids), do: ids |> Enum.map(&@by_id[&1].price) |> Enum.sum()

  @doc "The groups of `count` seats that lie side by side, best first: near the stage and near the middle."
  def groups(count) do
    {cx, _} = @center

    @seats
    |> Enum.chunk_by(&String.replace(&1.id, ~r/\d+$/, ""))
    |> Enum.flat_map(&Enum.chunk_every(&1, count, 1, :discard))
    # Not across an aisle.
    |> Enum.filter(fn group ->
      group |> Enum.zip(tl(group)) |> Enum.all?(fn {a, b} -> distance(a, b) < @pitch * 1.3 end)
    end)
    |> Enum.sort_by(fn group -> Enum.sum_by(group, &(&1.y + abs(&1.x - cx) * 1.2)) end)
  end

  defp distance(a, b), do: :math.sqrt((a.x - b.x) ** 2 + (a.y - b.y) ** 2)
end
