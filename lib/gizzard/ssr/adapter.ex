defmodule Gizzard.SSR.Adapter do
  @moduledoc """
  What `Gizzard.SSR` renders islands with. `Gizzard.SSR.Node` and `Gizzard.SSR.Vite` are the two that Gizzard has.

  An application names one, with its options:

      config :gizzard, :ssr, {Gizzard.SSR.Node, bundle: {:my_app, "priv/ssr/server.mjs"}}

  Gizzard's application starts the adapter's `child_spec/1` with those options. `render/2` is called in the
  request's process, with the same options and `nonce:`. It must answer within a time budget of its own: the plug
  waits for it.
  """

  @typedoc """
  One island of a page: the DOM id of its host, its name, the host's `data-*` attributes that carry its props, and
  the rows of each of its streams, as the page holds them.
  """
  @type island :: %{
          id: String.t(),
          name: String.t(),
          attributes: %{String.t() => String.t()},
          rows: %{String.t() => [%{id: String.t(), row: String.t()}]}
        }

  @typedoc """
  `script` is Solid's hydration script and `preload` the URLs of the chunks that the islands need. `islands` has
  the HTML or the error of each island by its DOM id.
  """
  @type result :: %{
          script: String.t(),
          preload: [String.t()],
          islands: %{String.t() => {:ok, String.t()} | {:error, String.t()}}
        }

  @doc "The process that the adapter needs, if any."
  @callback child_spec(keyword) :: Supervisor.child_spec()

  @doc """
  Renders the islands of one page. `{:error, :timeout}` means that the render took longer than the adapter allows,
  and any other error that the renderer is not available. A string as the reason is printed in the log, so it must
  hold nothing of the page.
  """
  @callback render([island], keyword) ::
              {:ok, result} | {:error, :timeout | atom | String.t()}
end
