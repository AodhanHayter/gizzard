defmodule DemoWeb.Router do
  use DemoWeb, :router

  # region: csp
  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {DemoWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :put_content_security_policy
    # Last, so that the nonce is assigned. It puts it on the scripts of server rendering.
    plug Gizzard.SSR, nonce: :csp_nonce
  end

  # A strict policy: only scripts with this request's nonce run, and what they import.
  defp put_content_security_policy(conn, _opts) do
    nonce = 16 |> :crypto.strong_rand_bytes() |> Base.encode64(padding: false)

    conn
    |> assign(:csp_nonce, nonce)
    |> put_resp_header(
      "content-security-policy",
      "script-src 'nonce-#{nonce}'; object-src 'none'; base-uri 'self'; frame-ancestors 'self'"
    )
  end

  # endregion

  scope "/", DemoWeb do
    pipe_through :browser

    # One session for all pages, so that the links between them stay live.
    live_session :default, session: {__MODULE__, :buyer, []} do
      live "/", HomeLive
      live "/seats", SeatsLive
      live "/board", BoardLive
      live "/beam", BeamLive
      # region: hello_route
      live "/gizzard", HelloLive
      # endregion
      live "/shop", ShopLive
      live "/feed", FeedLive
      live "/panel", PanelLive
      live "/signup", SignupLive
      live "/rsvp", RsvpLive
    end
  end

  @doc """
  A new buyer for each page load. It is signed into the page, so it is the same after a lost connection, and two tabs
  of one browser are two buyers.
  """
  def buyer(_conn),
    do: %{"buyer" => Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)}
end
