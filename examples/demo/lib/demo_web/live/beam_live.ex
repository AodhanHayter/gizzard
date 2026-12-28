defmodule DemoWeb.BeamLive do
  @moduledoc """
  The system that serves this page, measured 20 times a second. Its two versions share the server side: the `beam`
  island, which gets each sample as a push, and `?version=liveview`, which draws on the server.
  """
  use DemoWeb, :live_view

  alias Demo.Beam
  alias Demo.Beam.Load

  # Of the plain version: every fifth sample is drawn, four times a second.
  @redraw 5
  @width 900

  def mount(_params, _session, socket) do
    if connected?(socket), do: Beam.subscribe()
    {_, top} = Beam.top()

    {:ok,
     assign(socket,
       page_title: "Inside the BEAM",
       version: nil,
       facts: Beam.facts(),
       history: %{last: 0, samples: []},
       top: top,
       running: Load.running(),
       started: 0,
       process: nil,
       lines: nil,
       seconds: 30,
       sort: "work"
     )}
  end

  def handle_params(params, _uri, socket) do
    if params["version"] == "liveview" do
      {:noreply, socket |> assign(version: "liveview") |> draw()}
    else
      # The first response is without it, so that the page is small. It comes over the socket.
      {last, samples} = if connected?(socket), do: Beam.history(), else: {0, []}
      {:noreply, assign(socket, version: "gizzard", history: %{last: last, samples: samples})}
    end
  end

  def handle_event("start", %{"kind" => kind}, socket) when is_binary(kind) do
    case Load.start(kind) do
      :ok -> socket |> assign(running: kind) |> update(:started, &(&1 + 1)) |> answer(true)
      :refused -> answer(socket, false)
    end
  end

  def handle_event("select", params, socket) do
    id = params["id"]
    {:noreply, assign(socket, process: if(is_binary(id), do: Beam.describe(id)))}
  end

  def handle_event("sort", %{"by" => by}, socket) when by in ~w(work memory queue),
    do: {:noreply, assign(socket, sort: by)}

  def handle_event("seconds", %{"seconds" => seconds}, socket) when seconds in ~w(10 30 90),
    do: {:noreply, socket |> assign(seconds: String.to_integer(seconds)) |> draw()}

  def handle_info({:sample, n, values}, %{assigns: %{version: "gizzard"}} = socket),
    do: {:noreply, push_beam(socket, "beam", :sample, %{n: n, values: values})}

  def handle_info({:sample, n, _}, socket),
    do: {:noreply, if(rem(n, @redraw) == 0, do: draw(socket), else: socket)}

  def handle_info({:top, n, rows}, socket) do
    socket =
      if socket.assigns.version == "gizzard",
        do: push_beam(socket, "beam", :top, %{n: n, rows: rows}),
        else: assign(socket, top: rows)

    # It keeps its name when it has ended.
    {:noreply,
     update(socket, :process, fn process ->
       process && (Beam.describe(process.id) || %{process | status: :ended})
     end)}
  end

  def handle_info({:running, kind}, socket), do: {:noreply, assign(socket, running: kind)}

  # The plain version's buttons send the same event, which has no island to answer to.
  defp answer(%{assigns: %{version: "gizzard"}} = socket, ok),
    do: reply_beam(socket, :start, %{ok: ok})

  defp answer(socket, _ok), do: {:noreply, socket}

  # The lines of the plain version, as paths of an SVG. A point is the mean of a few samples.
  defp draw(%{assigns: %{seconds: seconds}} = socket) do
    {_, samples} = Beam.history(seconds * 20)
    points = samples |> Enum.reject(&is_nil/1) |> Enum.chunk_every(max(div(seconds * 20, 150), 1))

    lines =
      for {name, value} <- [
            {"Load, %", fn [_, _, _, _, _, _ | load] -> Enum.sum(load) / length(load) end},
            {"Waiting to run", &hd/1},
            {"Processes", &Enum.at(&1, 1)},
            {"Memory, MB", &(Enum.sum(Enum.slice(&1, 2, 4)) / 1024)}
          ] do
        values = Enum.map(points, &(Enum.sum_by(&1, value) / length(&1)))
        %{name: name, now: round(List.last(values) || 0), path: path(values)}
      end

    assign(socket, lines: lines)
  end

  defp path([]), do: ""

  defp path(values) do
    top = max(Enum.max(values) * 1.1, 1)
    step = @width / max(length(values) - 1, 1)

    values
    |> Enum.with_index(fn value, index ->
      "#{round(index * step)} #{round(100 - value / top * 96)}"
    end)
    |> then(&("M" <> Enum.join(&1, "L")))
  end

  def render(assigns) do
    ~H"""
    <main class="beam" data-lab-area>
      <.lab path="/beam" version={@version}>
        <p :if={@version == "gizzard"}>
          This version is one Solid island. Each measurement is a small push, and the browser draws. Zoom, pause and the
          way back in time never ask the server. You can build all of it in plain LiveView with a JavaScript hook and a
          chart library: Gizzard types the messages, and keeps the panel of a process a normal LiveView part.
        </p>
        <p :if={@version == "liveview"}>
          This version is plain LiveView, with no JavaScript of its own. The server draws the lines and sends them whole,
          so it does so four times a second and not twenty. There is no way back in time, and no value under the mouse.
        </p>
      </.lab>
      <.beam
        :if={@version == "gizzard"}
        class="beam-body"
        facts={@facts}
        history={@history}
        top={@top}
        running={@running}
        started={@started}
        selected={@process && @process.id}
        on_start="start"
        on_select="select"
      >
        <:process>
          <.process :if={@process} process={@process} />
        </:process>
      </.beam>
      <.plain
        :if={@version == "liveview"}
        lines={@lines}
        top={@top}
        sort={@sort}
        seconds={@seconds}
        running={@running}
        started={@started}
        process={@process}
      />
    </main>
    """
  end

  attr :process, :map, required: true

  # Both versions show this. In the island it is a slot, and LiveView updates it once a second.
  defp process(assigns) do
    ~H"""
    <section class="process" aria-label="Process">
      <h2>{@process.name}</h2>
      <dl>
        <div :for={
          {name, value} <- [
            {"Pid", @process.id},
            {"State", @process.status},
            {"Started as", @process.started},
            {"Doing", @process.doing},
            {"Memory", "#{div(@process.memory, 1024)} kB"},
            {"Messages waiting", @process.queue},
            {"Links", @process.links},
            {"Collections", @process.collections}
          ]
        }>
          <dt>{name}</dt>
          <dd>{value}</dd>
        </div>
      </dl>
    </section>
    """
  end

  attr :lines, :list, required: true
  attr :top, :list, required: true
  attr :sort, :string, required: true
  attr :seconds, :integer, required: true
  attr :running, :string, required: true
  attr :started, :integer, required: true
  attr :process, :any, required: true

  defp plain(assigns) do
    key = String.to_existing_atom(assigns.sort)

    assigns =
      assign(assigns, rows: assigns.top |> Enum.sort_by(& &1[key], :desc) |> Enum.take(10))

    ~H"""
    <div id="plain" class="beam-body" data-lab-shown={@started} data-lab-saved={@started}>
      <div class="traces">
        <header class="beam-bar">
          <h1>Inside the BEAM</h1>
          <div class="beam-loads">
            <button
              :for={
                {kind, label} <- [
                  {"processes", "Start 10,000 processes"},
                  {"work", "Fill the schedulers"},
                  {"memory", "Take 100 MB"}
                ]
              }
              type="button"
              class="btn btn-sm"
              phx-click="start"
              phx-value-kind={kind}
              disabled={@running != nil}
            >
              {label}
            </button>
          </div>
          <div class="beam-loads">
            <button
              :for={seconds <- [10, 30, 90]}
              type="button"
              class={["btn btn-sm", @seconds == seconds && "btn-active"]}
              phx-click="seconds"
              phx-value-seconds={seconds}
            >
              {seconds} s
            </button>
          </div>
        </header>
        <section :for={line <- @lines} class="trace">
          <h2>{line.name} <b>{line.now}</b></h2>
          <svg viewBox="0 0 900 100" preserveAspectRatio="none" aria-hidden="true">
            <path d={line.path} vector-effect="non-scaling-stroke" />
          </svg>
        </section>
      </div>
      <aside class="beam-side">
        <table class="top">
          <thead>
            <tr>
              <th>Process</th>
              <th :for={{by, label} <- [{"work", "Work/s"}, {"memory", "Memory"}, {"queue", "Queue"}]}>
                <button
                  type="button"
                  phx-click="sort"
                  phx-value-by={by}
                  aria-pressed={"#{@sort == by}"}
                >{label}</button>
              </th>
            </tr>
          </thead>
          <tbody>
            <tr :for={row <- @rows} :key={row.id}>
              <td>
                <button type="button" phx-click="select" phx-value-id={row.id}>{row.name}</button>
              </td>
              <td>{row.work}</td>
              <td>{div(row.memory, 1024)} kB</td>
              <td>{row.queue}</td>
            </tr>
          </tbody>
        </table>
        <.process :if={@process} process={@process} />
      </aside>
    </div>
    """
  end
end
