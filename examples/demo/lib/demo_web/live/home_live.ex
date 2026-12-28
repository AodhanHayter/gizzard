defmodule DemoWeb.HomeLive do
  @moduledoc "The first page: what the others show."
  use DemoWeb, :live_view

  alias Demo.{Beam, Board}
  alias Demo.Tickets.{BoxOffice, Venue}

  @basics [
    {"/shop", "Shop", "Props, events with an optimistic update, replies and a push"},
    {"/feed", "Feed", "A LiveView stream"},
    {"/panel", "Panel", "HEEx slots inside an island"},
    {"/signup", "Signup", "A form with an Ecto changeset, and an upload"},
    {"/rsvp", "RSVP", "The same island with an AshPhoenix form"},
    {"/gizzard", "Hello", "The island that the installer writes"}
  ]

  def mount(_params, _session, socket) do
    if connected?(socket), do: BoxOffice.subscribe()
    {:ok, socket |> assign(basics: @basics, board: board(), heat: heat()) |> count()}
  end

  def handle_info({:seats, _, _}, socket), do: {:noreply, count(socket)}
  def handle_info(_, socket), do: {:noreply, socket}

  defp count(socket),
    do: assign(socket, free: length(Venue.seats()) - length(BoxOffice.taken()))

  def render(assigns) do
    ~H"""
    <main class="home">
      <header>
        <h1>Solid where the page has to move. LiveView everywhere else.</h1>
        <p>
          Each demo comes in two versions with the same server side: one with a Gizzard island, one in plain
          LiveView. Switch between them, add a delay, and feel where they differ.
        </p>
      </header>

      <.link navigate={~p"/seats"} class="home-demo">
        <svg viewBox="0 0 1120 700" aria-hidden="true">
          <path class="stage" d="M440 28h240l-22 96q-98 26-196 0z" />
          <g :for={section <- Venue.sections()} class={"seat-#{section.id}"}>
            <path :for={row <- section.rows} class="home-row" d={dots(row.xy)} />
          </g>
        </svg>
        <div>
          <h2>Seat map</h2>
          <p>
            Pan and zoom a concert hall while others buy. Look at the stage from every seat, hold yours at
            once, and lose one to somebody faster.
          </p>
          <p class="home-count"><b>{@free}</b> of {length(Venue.seats())} seats are free now</p>
        </div>
      </.link>

      <div class="home-pair">
        <.link navigate={~p"/board"} class="home-demo home-board">
          <div class="home-columns" aria-hidden="true">
            <ul :for={labels <- @board}>
              <li :for={label <- labels} class={"label-#{label}"}></li>
            </ul>
          </div>
          <h2>Team board</h2>
          <p>
            Drag cards while colleagues drag theirs. A move shows at once, comes back if the server refuses it, and
            can be undone. The open card is a LiveView form.
          </p>
        </.link>
        <.link navigate={~p"/beam"} class="home-demo home-beam">
          <svg viewBox="0 0 80 24" preserveAspectRatio="none" aria-hidden="true">
            <rect
              :for={{x, y, load} <- @heat}
              x={x}
              y={y}
              width="1"
              height="2.6"
              fill-opacity={load}
            />
          </svg>
          <h2>BEAM monitor</h2>
          <p>
            The system that serves this page, 20 times a second. Start 10,000 processes, watch the schedulers take
            them, and go back in time to see which were busy.
          </p>
        </.link>
      </div>

      <section>
        <h2>One feature at a time</h2>
        <ul class="home-basics">
          <li :for={{path, name, shows} <- @basics}>
            <.link navigate={path}>{name}</.link>
            <span>{shows}</span>
          </li>
        </ul>
      </section>
    </main>
    """
  end

  # The labels of the cards in each column, as the board is now.
  defp board do
    cards = Enum.sort_by(Board.cards(), & &1.rank)

    for column <- Board.columns(),
        do: for(card <- cards, card.column == column.id, do: card.label) |> Enum.take(7)
  end

  # The load of the first eight schedulers in the last four seconds: x, y and how much.
  defp heat do
    {_, samples} = Beam.history(80)

    for {[_, _, _, _, _, _ | loads], x} <- Enum.with_index(samples),
        {load, y} <- loads |> Enum.take(8) |> Enum.with_index(),
        do: {x, y * 3, Float.round(0.08 + 0.92 * :math.sqrt(load / 100), 2)}
  end

  # A line of no length with a round cap is a dot, so a row of seats is one path.
  defp dots(xy), do: xy |> Enum.chunk_every(2) |> Enum.map(fn [x, y] -> "M#{x} #{y}h0" end)
end
