defmodule UiKitWeb.Router do
  use Phoenix.Router, helpers: false

  import Phoenix.Controller
  import Phoenix.LiveView.Router
  import Plug.Conn

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {UiKitWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :put_content_security_policy
    plug Gizzard.SSR, nonce: :csp_nonce
  end

  # Only scripts with this request's nonce run, and what they import.
  defp put_content_security_policy(conn, _opts) do
    nonce = 16 |> :crypto.strong_rand_bytes() |> Base.encode64(padding: false)

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header(
      "content-security-policy",
      "script-src 'nonce-#{nonce}'; object-src 'none'; base-uri 'self'; frame-ancestors 'self'"
    )
  end

  scope "/", UiKitWeb do
    pipe_through :browser

    live_session :default do
      live "/", SolidLive
      live "/heex", HeexLive
      live "/dialog", DialogLive
    end
  end
end
