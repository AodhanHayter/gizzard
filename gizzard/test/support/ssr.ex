defmodule Gizzard.TestApp.SSR do
  @moduledoc false
  # The test application renders on the server with `Gizzard.SSR` and Gizzard's own adapters. This module lets a
  # request choose among them, which one configuration cannot: it is a plug that runs before `Gizzard.SSR`, and
  # the adapter that the configuration names.
  #
  #   ?dev=vite     the Vite development server renders, and serves the client
  #   ?pool=        `tight` has a short time budget, `broken` a bundle that fails at boot, `stopped` none running
  #   ?csp=strict   a Content-Security-Policy that allows only scripts with the nonce
  #   ?csp=block    one that allows the application's own script, and no inline one

  @behaviour Plug
  @behaviour Gizzard.SSR.Adapter

  import Plug.Conn

  alias Gizzard.SSR.Adapter
  alias Gizzard.SSR.Node, as: Pool
  alias Gizzard.SSR.Vite
  alias Gizzard.TestApp

  @vite "http://localhost:4748"

  @doc "The address of the Vite development server that the browser suite starts."
  def vite, do: @vite

  @doc "The pools of Node processes, for the application that serves the browser suite."
  def pools do
    bundle = TestApp.bundle("server/server.mjs")

    for {name, opts} <- [
          # The default name, the pool's module, which `Gizzard.SSR.Node` uses on its own.
          {Pool, [bundle: bundle, pool_size: 4]},
          {:tight_pool, [bundle: bundle, pool_size: 2]},
          {:broken_pool, [bundle: Path.expand("broken_bundle.mjs", __DIR__), pool_size: 1]}
        ],
        do: Pool.child_spec([name: name] ++ opts)
  end

  @impl Plug
  def init(opts), do: opts

  @impl Plug
  def call(conn, _opts) do
    conn = fetch_query_params(conn)
    Process.put(__MODULE__, choice(conn.query_params))
    nonce = Base.url_encode64(:crypto.strong_rand_bytes(12))

    conn |> policy(conn.query_params["csp"], nonce) |> assign(:csp_nonce, nonce)
  end

  defp choice(%{"dev" => "vite"}), do: :vite
  defp choice(%{"pool" => "tight"}), do: :tight_pool
  defp choice(%{"pool" => "broken"}), do: :broken_pool
  defp choice(%{"pool" => "stopped"}), do: :stopped_pool
  defp choice(_), do: Pool

  defp policy(conn, "strict", nonce),
    do: put_resp_header(conn, "content-security-policy", "script-src 'nonce-#{nonce}'")

  defp policy(conn, "block", _nonce),
    do: put_resp_header(conn, "content-security-policy", "script-src 'self'")

  defp policy(conn, _, _), do: conn

  @impl Adapter
  def child_spec(_opts), do: %{id: __MODULE__, start: {Function, :identity, [:ignore]}}

  @impl Adapter
  def render(batch, opts) do
    case Process.get(__MODULE__, Pool) do
      :vite ->
        Vite.render(batch, [url: @vite, timeout: 30_000] ++ opts)

      :tight_pool ->
        Pool.render(batch, [name: :tight_pool, timeout: 300] ++ opts)

      pool ->
        # A first render after a boot can take longer than the default budget on a busy machine.
        Pool.render(batch, [name: pool, timeout: 5_000] ++ opts)
    end
  end
end
