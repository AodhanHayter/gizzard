defmodule DemoWeb.SeatsLive do
  @moduledoc """
  A concert hall where others buy while you look. The page has two versions with the same server side: the `seat_map`
  island, and `?version=liveview`, which has no island and no JavaScript of its own.
  """
  use DemoWeb, :live_view

  alias Demo.Tickets.{BoxOffice, Order, Venue}

  def mount(_params, %{"buyer" => buyer}, socket) do
    hold =
      if connected?(socket) do
        BoxOffice.subscribe()
        BoxOffice.arrive(buyer, self())
      else
        %{seats: [], seconds_left: nil}
      end

    {:ok,
     socket
     |> assign(page_title: "Seat map", buyer: buyer, hold: hold, sold: nil, ended: false)
     |> assign(form: order_form(%{}))
     |> stream_configure(:seats, dom_id: &"seat-#{&1.id}")
     |> stream_configure(:taken, dom_id: &"taken-#{&1.id}")}
  end

  # Each version gets the stream that it shows, and the other one is emptied.
  def handle_params(params, _uri, socket) do
    taken = BoxOffice.taken()

    if params["version"] == "liveview" do
      state = Map.new(taken, &{&1.id, &1.sold})
      seats = Enum.map(Venue.seats(), &seat_row(&1, state[&1.id], socket.assigns.hold.seats))

      {:noreply,
       socket
       |> assign(version: "liveview")
       |> stream(:seats, seats, reset: true)
       |> stream(:taken, [], reset: true)}
    else
      {:noreply,
       socket
       |> assign(version: "gizzard")
       |> stream(:seats, [], reset: true)
       |> stream(:taken, taken, reset: true)}
    end
  end

  # The payloads come from the browser: the box office knows its seats and refuses the rest.
  def handle_event("hold", %{"seats" => ids, "rival" => rival}, socket)
      when is_list(ids) and length(ids) <= 6 do
    # The switch "Beat me to the next seat" of the island: somebody else asks first.
    if rival == true, do: rival_takes(ids)

    case BoxOffice.hold(socket.assigns.buyer, ids) do
      {:ok, hold} -> socket |> put_hold(hold) |> reply_seat_map(:hold, %{taken: []})
      {:taken, taken} -> reply_seat_map(socket, :hold, %{taken: taken})
      {:error, :refused} -> reply_seat_map(socket, :hold, %{taken: []})
    end
  end

  def handle_event("best", %{"count" => count}, socket) when count in 1..6 do
    {:ok, hold} = BoxOffice.hold_best(socket.assigns.buyer, count)
    socket |> put_hold(hold) |> reply_seat_map(:best, %{seats: hold.seats})
  end

  def handle_event("release", %{"seats" => ids}, socket)
      when is_list(ids) and length(ids) <= 6,
      do: {:noreply, put_hold(socket, BoxOffice.release(socket.assigns.buyer, ids))}

  def handle_event("toggle", %{"seat" => id}, socket) when is_binary(id) do
    %{buyer: buyer, hold: hold} = socket.assigns

    if id in hold.seats do
      {:noreply, put_hold(socket, BoxOffice.release(buyer, [id]))}
    else
      case BoxOffice.hold(buyer, [id]) do
        {:ok, hold} -> {:noreply, put_hold(socket, hold)}
        _ -> {:noreply, socket}
      end
    end
  end

  def handle_event("validate", %{"order" => params}, socket),
    do: {:noreply, assign(socket, form: order_form(params, :validate))}

  def handle_event("buy", %{"order" => params}, socket) do
    case params |> Order.changeset() |> Ecto.Changeset.apply_action(:insert) do
      {:ok, order} ->
        case BoxOffice.buy(socket.assigns.buyer) do
          # The time ran out while the form was on its way.
          [] ->
            {:noreply, end_hold(socket)}

          seats ->
            {:noreply,
             socket
             |> put_hold(%{seats: [], seconds_left: nil})
             |> assign(sold: %{seats: seats, email: order.email}, form: order_form(%{}))}
        end

      {:error, changeset} ->
        {:noreply, assign(socket, form: to_form(changeset, as: "order"))}
    end
  end

  def handle_event("again", _params, socket), do: {:noreply, assign(socket, sold: nil)}

  def handle_info({:seats, taken, freed}, socket), do: {:noreply, show(socket, taken, freed)}

  # A new hold can have begun before this message came.
  def handle_info({:hold_ended, buyer}, %{assigns: %{buyer: buyer}} = socket) do
    case BoxOffice.held(buyer) do
      %{seats: []} -> {:noreply, end_hold(socket)}
      hold -> {:noreply, put_hold(socket, hold)}
    end
  end

  def handle_info({:hold_ended, _}, socket), do: {:noreply, socket}

  defp end_hold(socket),
    do: socket |> put_hold(%{seats: [], seconds_left: nil}) |> assign(ended: true)

  defp put_hold(socket, hold) do
    before = socket.assigns.hold.seats
    held = for id <- hold.seats, do: %{id: id, sold: false}

    # The box office tells everybody. Showing it here too puts it into the same message as the hold.
    socket |> assign(hold: hold, sold: nil, ended: false) |> show(held, before -- hold.seats)
  end

  defp show(%{assigns: %{version: "gizzard"}} = socket, taken, freed) do
    socket = Enum.reduce(freed, socket, &stream_delete_by_dom_id(&2, :taken, "taken-#{&1}"))
    stream(socket, :taken, taken)
  end

  defp show(socket, taken, freed) do
    mine = socket.assigns.hold.seats

    rows =
      Enum.map(taken, &seat_row(Venue.seat(&1.id), &1.sold, mine)) ++
        Enum.map(freed, &seat_row(Venue.seat(&1), nil, mine))

    Enum.reduce(rows, socket, &stream_insert(&2, :seats, &1, update_only: true))
  end

  defp seat_row(seat, sold, mine) do
    state =
      cond do
        seat.id in mine -> "mine"
        sold == nil -> "free"
        sold -> "sold"
        true -> "held"
      end

    Map.put(seat, :state, state)
  end

  defp rival_takes(ids) do
    rival = make_ref()
    BoxOffice.hold(rival, ids)

    # The seat is free again after a while, whatever becomes of this page.
    Task.start(fn ->
      Process.sleep(8_000)
      BoxOffice.release(rival, ids)
    end)
  end

  defp order_form(params, action \\ nil),
    do: params |> Order.changeset() |> Map.put(:action, action) |> to_form(as: "order")

  def render(assigns) do
    ~H"""
    <main class="hall" data-lab-area>
      <.lab path="/seats" version={@version}>
        <p :if={@version == "gizzard"}>
          This version is one Solid island. The server side is the same. You can build all of it in plain LiveView with
          JavaScript hooks: Gizzard saves you from writing the state, the undo, the types and the server rendering
          between the two.
        </p>
        <p :if={@version == "liveview"}>
          This version is plain LiveView: a stream of seats, and no JavaScript of its own. The seat that you click changes
          at once here too, with phx-click-loading. "Click to result" times the basket, which waits for the server. The
          zoom has three steps, with LiveView's JS commands, and hovering can only show a title.
        </p>
      </.lab>
      <.seat_map
        :if={@version == "gizzard"}
        class="hall-body"
        sections={Venue.sections()}
        taken={@streams.taken}
        mine={@hold.seats}
        seconds_left={@hold.seconds_left}
        max_seats={BoxOffice.max_seats()}
        on_hold="hold"
        on_best="best"
        on_release="release"
      >
        <:checkout>
          <.checkout form={@form} seats={@hold.seats} sold={@sold} ended={@ended} />
        </:checkout>
      </.seat_map>
      <div :if={@version == "liveview"} id="plain" class="hall-body">
        <.plain_map seats={@streams.seats} />
        <.plain_basket hold={@hold} form={@form} sold={@sold} ended={@ended} />
      </div>
    </main>
    """
  end

  attr :seats, :any, required: true

  # What LiveView does well without a hook: the stream sends one seat at a time, `phx-click-loading` shows the click at
  # once, and the browser scrolls.
  defp plain_map(assigns) do
    ~H"""
    <div class="hall-map">
      <div class="hall-scroll">
        <svg
          viewBox={"0 0 #{Venue.width()} #{Venue.height()}"}
          id="plain-hall"
          role="group"
          aria-label="Seat map"
        >
          <path class="stage" d="M440 28h240l-22 96q-98 26-196 0z" />
          <text class="stage-name" x="560" y="86">Stage</text>
          <g id="plain-seats" phx-update="stream">
            <circle
              :for={{dom_id, seat} <- @seats}
              id={dom_id}
              class={"seat seat-#{seat.section}"}
              data-state={seat.state}
              cx={seat.x}
              cy={seat.y}
              r="4.4"
              phx-click={seat.state in ~w(free mine) && "toggle"}
              phx-value-seat={seat.id}
            >
              <title>{seat.name}, €{seat.price}</title>
            </circle>
          </g>
        </svg>
      </div>
      <div class="hall-zoom">
        <button
          :for={by <- [4, 2, 1]}
          type="button"
          phx-click={JS.set_attribute({"style", "width: #{by * 100}%"}, to: "#plain-hall")}
          aria-label={"Zoom #{by} times"}
        >
          {by}×
        </button>
      </div>
    </div>
    """
  end

  attr :hold, :map, required: true
  attr :form, :any, required: true
  attr :sold, :any, required: true
  attr :ended, :boolean, required: true

  defp plain_basket(assigns) do
    ~H"""
    <aside class="hall-panel">
      <.concert />
      <section
        data-lab-shown={Enum.join(@hold.seats, " ")}
        data-lab-saved={Enum.join(@hold.seats, " ")}
      >
        <p :if={@hold.seats == [] and !@sold} class="hall-hint">Click a seat to hold it.</p>
        <ul class="basket">
          <li :for={id <- @hold.seats} :key={id}>
            <span>{Venue.seat(id).name}</span>
            <span class="basket-price">€{Venue.seat(id).price}</span>
            <button
              type="button"
              phx-click="toggle"
              phx-value-seat={id}
              aria-label={"Give back #{Venue.seat(id).name}"}
            >
              ×
            </button>
          </li>
        </ul>
        <p :if={@hold.seats != []} class="basket-total">
          <span>Total</span> <span>€{Venue.total(@hold.seats)}</span>
        </p>
      </section>
      <.checkout form={@form} seats={@hold.seats} sold={@sold} ended={@ended} />
    </aside>
    """
  end

  defp concert(assigns) do
    ~H"""
    <header class="concert">
      <h1>The Long Quiet</h1>
      <p>Nightjar Quintet, Saturday 13 March, 20:00</p>
    </header>
    """
  end

  attr :form, :any, required: true
  attr :seats, :list, required: true
  attr :sold, :any, required: true
  attr :ended, :boolean, required: true

  # Both versions show this. In the island it is a slot: a LiveView form, validated by an Ecto changeset.
  defp checkout(assigns) do
    ~H"""
    <p :if={@ended} id="ended" role="status">
      Your five minutes are over, and the seats are free again.
    </p>
    <div :if={@sold} id="sold" class="sold" role="status">
      <h2>Enjoy the concert</h2>
      <p>
        {length(@sold.seats)} {if length(@sold.seats) == 1, do: "ticket", else: "tickets"} for {@sold.email}
      </p>
      <ul>
        <li :for={id <- @sold.seats}>{Venue.seat(id).name}</li>
      </ul>
      <button type="button" class="btn btn-sm" phx-click="again">Choose more seats</button>
    </div>
    <.form
      :if={@seats != []}
      for={@form}
      id="order"
      phx-change="validate"
      phx-submit="buy"
      class="checkout"
    >
      <.input field={@form[:name]} label="Name" autocomplete="name" phx-debounce="blur" />
      <.input
        field={@form[:email]}
        type="email"
        label="Email"
        autocomplete="email"
        phx-debounce="blur"
      />
      <button class="btn btn-primary btn-block">Pay €{Venue.total(@seats)}</button>
      <p class="hall-hint">A demo: nothing is charged and no mail is sent.</p>
    </.form>
    """
  end
end
