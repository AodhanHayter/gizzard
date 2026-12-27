defmodule Gizzard.PlainRouter do
  @moduledoc false
  # Compiled for guides/server-rendering.md, and never called: the pipeline of `mix phx.new` with the plug. The example
  # application's own has a Content-Security-Policy, so its plug takes a nonce.
  use Phoenix.Router

  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Plug.Conn

  # region: pipeline
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {DemoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug Gizzard.SSR
  end

  # endregion
end
