defmodule UiKitWeb.Layouts do
  @moduledoc false
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <!DOCTYPE html>
    <html lang="en">
      <head>
        <meta charset="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="csrf-token" content={Phoenix.Controller.get_csrf_token()} />
        <%!-- Vite and UI SDK read the nonce here for the tags that they add. --%>
        <meta property="csp-nonce" nonce={@conn.assigns[:csp_nonce]} />
        <link rel="icon" href="data:," />
        <title>UI SDK · Gizzard</title>
        <PhoenixVite.Components.assets
          names={["js/app.js", "css/app.css"]}
          manifest={{:ui_kit, "priv/static/.vite/manifest.json"}}
          dev_server={PhoenixVite.Components.has_vite_watcher?(UiKitWeb.Endpoint)}
          to_url={&Phoenix.VerifiedRoutes.static_url(@conn, &1)}
          nonce={@conn.assigns[:csp_nonce]}
        />
      </head>
      <body>{@inner_content}</body>
    </html>
    """
  end

  def app(assigns) do
    ~H"""
    <nav class="flex gap-4 p-4">
      <.link navigate="/">Solid form</.link>
      <.link navigate="/heex">HEEx form</.link>
      <.link navigate="/dialog">Dialog</.link>
    </nav>
    <main class="max-w-md p-4">{@inner_content}</main>
    """
  end
end
