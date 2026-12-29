defmodule Gizzard.Setup.Layout do
  @moduledoc false
  # How a root layout loads the entry file: through `phoenix_vite`, which reads Vite's manifest, or by a fixed name,
  # which Vite writes only if its configuration says so.

  alias Gizzard.Setup.ViteConfig

  @type found :: :phoenix_vite | {:fixed, path :: String.t(), module? :: boolean()} | :unknown

  @spec entry(binary()) :: found()
  def entry(layout) do
    layout = Regex.replace(~r/<%!--.*?--%>|<!--.*?-->/s, layout, "")

    cond do
      layout =~ "PhoenixVite.Components.assets" ->
        :phoenix_vite

      match = Regex.run(~r/<script\b[^>]*?["'](\/assets\/[^"']*\bapp\.js)["'][^>]*>/s, layout) ->
        [tag, path] = match
        {:fixed, path, tag =~ ~r/\btype=["']module["']/}

      true ->
        :unknown
    end
  end

  @doc """
  What is wrong with how a layout loads the entry file, given the Vite configuration: `nil`, `{:broken, reason}`
  where the text is enough to know it, or `{:unclear, reason}`.
  """
  @spec problem(binary(), binary() | nil) :: nil | {:broken | :unclear, String.t()}
  def problem(layout, vite_config) do
    names_files? = vite_config != nil and ViteConfig.names_files?(vite_config)

    case entry(layout) do
      :phoenix_vite ->
        nil

      {:fixed, path, _} when vite_config != nil and not names_files? ->
        {:broken, "loads #{path}, a file that Vite does not write"}

      {:fixed, path, false} ->
        {:unclear,
         "loads #{path} without type=\"module\", which a file with a top-level `await` or an `import` needs"}

      {:fixed, path, true} ->
        {:unclear, "loads #{path}, and whether Vite writes that file was not checked"}

      :unknown ->
        {:unclear, "loads its scripts in a way that Gizzard does not read"}
    end
  end
end
