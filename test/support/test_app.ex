defmodule Gizzard.TestApp do
  @moduledoc false
  # The application that the tests drive. Test environment only.

  @port 4747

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
    plug :fetch_session
    plug :put_root_layout, html: {Gizzard.TestApp.Layouts, :root}
    plug :protect_from_forgery
  end

  # Server rendering, by the test plug in test/support/ssr_plug.ex.
  pipeline :ssr do
    plug Gizzard.TestApp.SSRPlug
  end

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
  end

  scope "/", Gizzard.TestApp do
    pipe_through [:browser, :ssr]

    live "/ssr", SsrLive
    live "/ssr/stale", StaleLive
    live "/ssr/ash", AshLive
  end
end

defmodule Gizzard.TestApp.Endpoint do
  @moduledoc false
  use Phoenix.Endpoint, otp_app: :gizzard

  @session_options [store: :cookie, key: "_gizzard_test", signing_salt: "gizzard-test"]

  socket "/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]]

  plug Plug.Static, at: "/assets", from: Path.expand("../../tmp/test_app/client", __DIR__)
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

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="csrf-token" content={Plug.CSRFProtection.get_csrf_token()} />
        <link rel="icon" href="data:," />
        <script type="module" src="/assets/app.js">
        </script>
      </head>
      <body>
        {@inner_content}
      </body>
    </html>
    """
  end
end
