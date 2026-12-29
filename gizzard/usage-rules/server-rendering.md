# Server rendering

`plug Gizzard.SSR` in the pipeline of the pages, and `config :gizzard, :ssr` for the adapter:

<!-- code: ../examples/demo/config/prod.exs#prod_ssr -->
```elixir
config :gizzard, ssr: {Gizzard.SSR.Node, bundle: {:demo, "priv/ssr/server.mjs"}}
```
<!-- /code -->

A component must render without a browser:

- Do not read `window` or `document` while it renders, or at the top of its module.
- Do not wait for an event's reply while it renders: there is no LiveView yet. Pass the data as a prop.
- Keep state in the component. A module's variables are shared by every request of a Node process.
- Return plain data from an async memo.
- An island that cannot render on the server takes `ssr={false}`, or `solid :name, ssr: false`.

The release needs Node 24 on `PATH`, and `vite build` must run before `mix release`. With a
Content-Security-Policy, give the plug the nonce's assign:

<!-- code: ../examples/demo/lib/demo_web/router.ex#csp -->
```elixir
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
```
<!-- /code -->
