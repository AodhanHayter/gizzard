defmodule UiKitWeb.Endpoint do
  use Phoenix.Endpoint, otp_app: :ui_kit

  @session_options [
    store: :cookie,
    key: "_ui_kit_key",
    signing_salt: "ui-sdk-example",
    same_site: "Lax"
  ]

  socket "/live", Phoenix.LiveView.Socket,
    websocket: [connect_info: [session: @session_options]],
    longpoll: [connect_info: [session: @session_options]]

  plug Plug.Static, at: "/", from: :ui_kit, only: ["assets"]

  if code_reloading? do
    socket "/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket
    plug Phoenix.LiveReloader
    plug Phoenix.CodeReloader
  end

  plug Plug.Parsers,
    parsers: [:urlencoded, :multipart, :json],
    pass: ["*/*"],
    json_decoder: Phoenix.json_library()

  plug Plug.Session, @session_options
  plug UiKitWeb.Router
end
