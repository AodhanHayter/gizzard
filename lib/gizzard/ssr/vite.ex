defmodule Gizzard.SSR.Vite do
  @moduledoc """
  The development adapter of `Gizzard.SSR`: it asks the running Vite development server, whose `gizzard/vite`
  plugin renders the islands with the application's components as they are now. There is no build step.

      # config/dev.exs
      config :gizzard, :ssr, {Gizzard.SSR.Vite, url: "http://localhost:5173"}

  Options:

    * `url:` - the address of the Vite development server. Default `http://localhost:5173`. The server answers
      only requests from its own machine, under the name `localhost`.
    * `timeout:` - the milliseconds that one page may take. Default 5000, because the first render after a change
      also compiles.
  """

  @behaviour Gizzard.SSR.Adapter

  alias Gizzard.SSR.Adapter

  @url "http://localhost:5173"
  @timeout 5_000
  @profile :gizzard_vite

  @impl Adapter
  def child_spec(_opts), do: %{id: __MODULE__, start: {__MODULE__, :start_link, []}}

  @doc false
  # There is nothing to supervise: the development server is not the application's.
  @spec start_link() :: :ignore
  def start_link, do: :ignore

  @impl Adapter
  def render(batch, opts) do
    url = Keyword.get(opts, :url, @url)
    timeout = Keyword.get(opts, :timeout, @timeout)
    body = JSON.encode!(%{islands: batch, nonce: opts[:nonce]})
    request = {String.to_charlist(url <> "/__gizzard/render"), [], ~c"application/json", body}
    http = [timeout: timeout, connect_timeout: timeout, autoredirect: false]

    case :httpc.request(:post, request, http, [body_format: :binary], profile()) do
      {:ok, {{_, 200, _}, _, answer}} ->
        Adapter.decode(answer)

      {:ok, {{_, status, _}, _, answer}} ->
        {:error, "the Vite server at #{url} answered #{status}: #{answer}"}

      {:error, :timeout} ->
        {:error, :timeout}

      {:error, _} ->
        {:error,
         "no Vite development server answers at #{url}. Start it, or give its address as url:"}
    end
  end

  # A profile of its own, so that the application's settings of `:httpc` are neither read nor changed. Vite may
  # listen on either address of localhost.
  defp profile do
    case :inets.start(:httpc, profile: @profile) do
      {:ok, _} -> :ok = :httpc.set_options([ipfamily: :inet6fb4], @profile)
      {:error, {:already_started, _}} -> :ok
    end

    @profile
  end
end
