defmodule Gizzard.TestApp do
  @moduledoc false
  # The application that the tests drive. Test environment only.

  @port 4747

  # The bundles that `npm run build:test-app` writes. `GIZZARD_LIVE_VIEW=main` has its own: see mix.exs.
  @bundles Path.expand(
             if(System.get_env("GIZZARD_LIVE_VIEW") == "main",
               do: "../../tmp/live_view_main/test_app",
               else: "../../tmp/test_app"
             ),
             __DIR__
           )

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

    Supervisor.start_link(
      [
        {Phoenix.PubSub, name: Gizzard.TestApp.PubSub},
        Gizzard.TestApp.SSRRenderer,
        Gizzard.TestApp.Seed,
        Gizzard.TestApp.Endpoint
      ],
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

  # Server rendering, by the test plug in test/support/ssr_plug.ex.
  pipeline :ssr do
    plug Gizzard.TestApp.SSRPlug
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
    live "/ssr/stale", StaleLive
    live "/ssr/ash", AshLive
    live "/ssr/nav", NavLive
    live "/ssr/links", LinksLive
    live "/ssr/panels", PanelsLive
    live "/ssr/streams", StreamsLive
    live "/ssr/slots", SlotsLive
    live "/ssr/nested", NestedLive
    live "/ssr/deferred", DeferredLive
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

  def root(assigns) do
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
        {@inner_content}
      </body>
    </html>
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
        <script type="module" src={bundle(@conn)}>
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

  defp bundle(%{query_params: %{"dev" => _}}), do: "/assets-dev/app.js"
  defp bundle(_conn), do: "/assets/app.js"
end
