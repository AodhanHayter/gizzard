defmodule Gizzard.TestApp.Seed do
  @moduledoc false
  # The rows that a stream page mounts with, by the page's `?t=` topic. A test changes them between the dead
  # render, the join and a rejoin.
  use Agent

  def start_link(_opts), do: Agent.start_link(fn -> %{} end, name: __MODULE__)

  def put(topic, ids), do: Agent.update(__MODULE__, &Map.put(&1, topic, ids))

  def ids(topic, default), do: Agent.get(__MODULE__, &Map.get(&1, topic, default))
end

defmodule Gizzard.TestApp.Lines do
  @moduledoc false
  # The stream operations as data, applied both to LiveView's streams and to a plain list. The list is what the
  # server intends: it follows the documented meaning of each operation.

  import Phoenix.Component, only: [assign: 2, update: 3]
  import Phoenix.LiveView

  alias Gizzard.TestApp.Seed

  def row(%{"id" => id} = op), do: %{id: to_string(id), text: op["text"] || "Line #{id}"}

  def apply_op(%{"op" => "insert"} = op, socket, streams) do
    opts =
      for {name, option} <- [{"at", :at}, {"limit", :limit}, {"update_only", :update_only}],
          value = op[name],
          value != nil,
          do: {option, value}

    socket = Enum.reduce(streams, socket, &stream_insert(&2, &1, row(op), opts))
    update(socket, :truth, &insert(&1, row(op), op))
  end

  def apply_op(%{"op" => "delete", "id" => id}, socket, streams) do
    socket = Enum.reduce(streams, socket, &stream_delete(&2, &1, row(%{"id" => id})))
    update(socket, :truth, fn rows -> Enum.reject(rows, &(&1.id == to_string(id))) end)
  end

  def apply_op(%{"op" => "reset", "ids" => ids} = op, socket, streams) do
    rows = Enum.map(ids, &row(%{"id" => &1}))
    opts = [reset: true] ++ if(op["limit"], do: [limit: op["limit"]], else: [])
    socket = Enum.reduce(streams, socket, &stream(&2, &1, rows, opts))
    assign(socket, truth: limit(rows, op["limit"]))
  end

  def apply_op(%{"op" => "prop"}, socket, _streams), do: update(socket, :v, &(&1 + 1))

  def apply_op(%{"op" => "seed", "ids" => ids}, socket, _streams) do
    Seed.put(socket.assigns.topic, ids)
    socket
  end

  def apply_op(%{"op" => "crash"}, _socket, _streams), do: raise("crash on purpose")

  defp insert(rows, row, op) do
    cond do
      index = Enum.find_index(rows, &(&1.id == row.id)) -> List.replace_at(rows, index, row)
      op["update_only"] -> rows
      true -> rows |> List.insert_at(op["at"] || -1, row) |> limit(op["limit"])
    end
  end

  # A positive limit keeps the first rows and a negative one the last.
  defp limit(rows, nil), do: rows
  defp limit(rows, count), do: Enum.take(rows, count)
end

defmodule Gizzard.TestApp.StreamsLive do
  @moduledoc false
  # A `Feed` island fed by a stream, beside a native stream of the same rows and the list that the server
  # intends (`#truth`). Every operation goes to all three.
  #
  #   ?t=topic   the rows to mount with come from `Gizzard.TestApp.Seed`
  #   ?n=1000    that many rows
  #   ?form=1    all of it is inside a `phx-change` form
  #   ?out=1     the island is rendered through `<.portal>` to a target outside that form
  #   ?bad=      one row, or the whole stream, is wrong: `struct`, `extra` or `list`
  #   ?only=     `native` or `island` renders only that one, for measurements
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Lines
  alias Gizzard.TestApp.Ops
  alias Gizzard.TestApp.Seed
  alias Phoenix.LiveView.JS

  @streams [:native, :lines]

  def mount(params, _session, socket) do
    topic = if connected?(socket), do: Ops.subscribe(params["t"]), else: params["t"]
    count = String.to_integer(params["n"] || "3")
    # Rows of ordinary length in a large page, so that its size says something.
    long = if count > 100, do: "Order line with a description of ordinary length, number "

    rows =
      for id <- Seed.ids(topic, Enum.to_list(1..count//1)),
          do: Lines.row(%{"id" => id, "text" => long && "#{long}#{id}"})

    {:ok,
     socket
     |> assign(
       topic: topic,
       truth: rows,
       v: 0,
       renders: 0,
       bad: params["bad"],
       only: params["only"]
     )
     |> assign(
       form: params["form"] == "1",
       out: params["out"] == "1",
       query: URI.encode_query(params)
     )
     |> stream_configure(:native, dom_id: &"native-#{&1.id}")
     |> stream(:native, rows)
     |> stream(:lines, bad(rows, params["bad"]))}
  end

  defp bad([first | rest], "struct"), do: [%URI{path: "SECRET", host: first.id} | rest] |> ids()
  defp bad([first | rest], "extra"), do: [Map.put(first, :password, "SECRET") | rest]
  defp bad(rows, _), do: rows

  # A stream needs an `:id` to make a DOM id.
  defp ids([struct | rest]), do: [Map.put(struct, :id, "1") | rest]

  # The page's buttons send `ops` as an event, and a test sends them from outside.
  def handle_event("ops", %{"ops" => ops}, socket), do: {:noreply, apply_ops(socket, ops)}

  def handle_event("change", _params, socket), do: {:noreply, socket}

  def handle_info({:ops, ops}, socket), do: {:noreply, apply_ops(socket, ops)}

  # `renders` counts the applied batches, so that a test knows when the page shows one.
  defp apply_ops(socket, ops) do
    socket = Enum.reduce(ops, socket, &Lines.apply_op(&1, &2, @streams))
    update(socket, :renders, &(&1 + 1))
  end

  def render(assigns) do
    ~H"""
    <div
      id="truth"
      data-process={inspect(self())}
      data-topic={@topic}
      data-renders={@renders}
      data-rows={if length(@truth) < 100, do: Enum.map_join(@truth, "\n", &"#{&1.id}:#{&1.text}")}
    >
    </div>
    <div id="ops">
      <button
        :for={{id, ops} <- buttons()}
        id={id}
        type="button"
        phx-click={JS.push("ops", value: %{ops: ops})}
      >
        {id}
      </button>
    </div>
    <.link id="away" navigate={"/streams/away?#{@query}"}>away</.link>
    <div id="outside"></div>
    <form :if={@form} id="form" phx-change="change">
      <input id="typed" name="typed" />
      <.lists {assigns} />
    </form>
    <.lists :if={!@form} {assigns} />
    """
  end

  defp buttons do
    [
      {"insert-end", [%{op: "insert", id: 7}]},
      {"insert-top", [%{op: "insert", id: 8, at: 0}]},
      {"update-first", [%{op: "insert", id: 1, text: "changed", update_only: true}]},
      {"delete-first", [%{op: "delete", id: 1}]},
      {"reset", [%{op: "reset", ids: [9, 2]}]},
      {"empty", [%{op: "reset", ids: []}]},
      {"bump", [%{op: "prop"}]}
    ]
  end

  defp lists(assigns) do
    ~H"""
    <ul :if={@only != "island"} id="native" phx-update="stream">
      <li :for={{dom_id, line} <- @streams.native} id={dom_id}>{line.text}</li>
    </ul>
    <.portal :if={@out} id="out" target="#outside">
      <.feed lines={@streams.lines} v={@v} />
    </.portal>
    <.stream_value :if={!@out and @bad == "list"} lines={@truth} />
    <.feed :if={!@out and @bad != "list" and @only != "native"} lines={@streams.lines} v={@v} />
    """
  end

  # A plain list where a stream belongs.
  defp stream_value(assigns), do: ~H"<.feed lines={@lines} />"
end

defmodule Gizzard.TestApp.StreamsAwayLive do
  @moduledoc false
  use Phoenix.LiveView

  def mount(params, _session, socket), do: {:ok, assign(socket, query: URI.encode_query(params))}

  def render(assigns) do
    ~H"""
    <p id="gone">away</p>
    <.link id="back" navigate={"/streams?#{@query}"}>back</.link>
    """
  end
end
