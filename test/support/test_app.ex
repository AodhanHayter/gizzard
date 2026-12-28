defmodule Gizzard.TestApp do
  @moduledoc false
  # The application that the tests drive. Test environment only.

  alias Ash.DataLayer.Ets.TableManager
  alias Ash.Domain.Info
  alias Gizzard.TestApp.SSR

  @port 4747

  # The bundles that `npm run build:test-app` writes.
  @bundles Path.expand("#{Gizzard.MixProject.tmp()}/test_app")

  def bundle(path), do: Path.join(@bundles, path)

  def start(opts) do
    Application.put_env(:gizzard, Gizzard.TestApp.Endpoint,
      adapter: Bandit.PhoenixAdapter,
      url: [host: "127.0.0.1", port: @port],
      http: [ip: {127, 0, 0, 1}, port: @port],
      server: Keyword.fetch!(opts, :server),
      secret_key_base: String.duplicate("gizzard-test", 6),
      live_view: [signing_salt: "gizzard-test"],
      pubsub_server: Gizzard.TestApp.PubSub,
      render_errors: [formats: [html: Gizzard.TestApp.ErrorHTML], layout: false]
    )

    Application.put_env(:gizzard, :ssr, SSR)

    # Older versions of Ash say that an in-memory table is not there while another process is making it.
    for resource <- Info.resources(Gizzard.TestApp.Domain),
        do: {:ok, _} = TableManager.start(resource, nil)

    # The pools start Node processes, so only the application that serves pages has them.
    pools = if Keyword.fetch!(opts, :server), do: SSR.pools(), else: []

    Supervisor.start_link(
      [{Phoenix.PubSub, name: Gizzard.TestApp.PubSub}] ++
        pools ++ [Gizzard.TestApp.Seed, Gizzard.TestApp.Endpoint],
      strategy: :one_for_one
    )
  end
end

defmodule Gizzard.TestApp.Router do
  @moduledoc false
  use Phoenix.Router
  import Phoenix.LiveView.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_query_params
    plug :fetch_session
    plug :put_root_layout, html: {Gizzard.TestApp.Layouts, :root}
    plug :protect_from_forgery
  end

  # Server rendering, as an application sets it up. The first plug is the test's own: see test/support/ssr.ex.
  pipeline :ssr do
    plug Gizzard.TestApp.SSR
    plug Gizzard.SSR, nonce: :csp_nonce
  end

  post "/ops/:topic", Gizzard.TestApp.Ops, []

  scope "/", Gizzard.TestApp do
    pipe_through :browser

    live "/basic", BasicLive
    live "/probe", ProbeLive
    live "/rows", RowsLive
    live "/isolation", IsolationLive
    live "/toggle", ToggleLive
    live "/stale", StaleLive
    live "/ash", AshLive
    live "/order", OrderLive
    live "/panels", PanelsLive
    live "/todos", TodosLive
    live "/nav", NavLive
    live "/nav/other", NavOtherLive
    live "/links", LinksLive
    live "/leave", LeaveLive
    live "/async", AsyncLive
    live "/keyless", KeylessLive
    live "/streams", StreamsLive
    live "/streams/away", StreamsAwayLive
    live "/slots", SlotsLive
    live "/slot-places", SlotPlacesLive
    live "/form-boundaries", FormBoundariesLive
    live "/streamed-cards", StreamedCardsLive
    live "/checkout", CheckoutLive
    live "/controls", ControlsLive
    live "/form-places", FormPlacesLive
    live "/map-form", MapFormLive
    live "/staff", StaffLive
    live "/spike/controls", SpikeControlsLive
    live "/spike/nested", SpikeNestedLive
    live "/spike/uploads", SpikeUploadsLive
    get "/dead", DeadPage, []

    live_session :rooted, root_layout: {Gizzard.TestApp.Layouts, :rooted} do
      live "/rooted", RootedLive
    end

    live_session :sticky, root_layout: {Gizzard.TestApp.Layouts, :sticky} do
      live "/sticky", RootedLive
      live "/sticky/other", NavOtherLive
    end
  end

  scope "/", Gizzard.TestApp do
    pipe_through [:browser, :ssr]

    live "/ssr", SsrLive
    live "/ssr/checkout", CheckoutLive
    live "/ssr/controls", ControlsLive
    live "/ssr/map-form", MapFormLive
    live "/ssr/staff", StaffLive
    live "/ssr/stale", StaleLive
    live "/ssr/ash", AshLive
    live "/ssr/nav", NavLive
    live "/ssr/links", LinksLive
    live "/ssr/panels", PanelsLive
    live "/ssr/streams", StreamsLive
    live "/ssr/slots", SlotsLive
    live "/ssr/nested", NestedLive
    live "/ssr/deferred", DeferredLive
    live "/ssr/server-only", ServerOnlyLive
    get "/ssr/dead", DeadPage, []

    live_session :ssr_rooted, root_layout: {Gizzard.TestApp.Layouts, :ssr_rooted} do
      live "/ssr/layouts", LayoutsLive
    end
  end
end

defmodule Gizzard.TestApp.Endpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :gizzard

  @session_options [store: :cookie, key: "_gizzard_test", signing_salt: "gizzard-test"]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  plug Plug.Static, at: "/assets", from: Gizzard.TestApp.bundle("client")
  # The development build of the same application, for what only it prints: `?dev=1`.
  plug Plug.Static, at: "/assets-dev", from: Gizzard.TestApp.bundle("client_dev")
  plug Plug.Session, @session_options
  plug Gizzard.TestApp.Router
end

defmodule Gizzard.TestApp.ErrorHTML do
  @moduledoc false
  def render(template, _assigns), do: template
end

defmodule Gizzard.TestApp.Layouts do
  @moduledoc false
  use Phoenix.Component

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.SSR

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <%!-- Vite puts this nonce on the tags that it adds when it loads a chunk. --%>
        <meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />
        <link rel="icon" href="data:," />
        <script type="module" src={bundle(@conn)} nonce={@conn.assigns[:csp_nonce]}>
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end

  # As `root`, with an island that can be used without a LiveView.
  def ssr_rooted(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />
        <link rel="icon" href="data:," />
        <script type="module" src={bundle(@conn)} nonce={@conn.assigns[:csp_nonce]}>
        </script>
      </head>
      <body>
        <.counter id="in-root-layout" label="root layout" count={1} />
        {@inner_content}
      </body>
    </html>
    """
  end

  # The app layout of a LiveView, with an island of its own.
  def app(assigns) do
    ~H"""
    <.counter id="in-app-layout" label="app layout" count={1} />
    {@inner_content}
    """
  end

  # As `root`, with an island that is outside the LiveView.
  def rooted(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <link rel="icon" href="data:," />
        <script type="module" src={bundle(@conn)} nonce={@conn.assigns[:csp_nonce]}>
        </script>
      </head>
      <body>
        <.panel id="root" qty={1} on_set_qty="set_a" />
        {@inner_content}
      </body>
    </html>
    """
  end

  # As `root`, with an island in a sticky LiveView, which live navigation leaves in place.
  def sticky(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <link rel="icon" href="data:," />
        <script type="module" src={bundle(@conn)}>
        </script>
      </head>
      <body>
        {live_render(@conn, Gizzard.TestApp.SlowPanelLive, sticky: true)}
        {@inner_content}
      </body>
    </html>
    """
  end

  defp bundle(%{query_params: %{"dev" => "vite"}}),
    do: SSR.vite() <> "/assets-dev/js/app.ts"

  defp bundle(%{query_params: %{"dev" => _}}), do: "/assets-dev/app.js"
  defp bundle(_conn), do: "/assets/app.js"
end
