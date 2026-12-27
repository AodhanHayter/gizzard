defmodule DemoWeb.Layouts do
  @moduledoc "The root layout, and the layout of the LiveViews, with the links between the pages."
  use DemoWeb, :html

  embed_templates "layouts/*"

  # "shop" for `DemoWeb.ShopLive`.
  defp page(view),
    do: view |> Module.split() |> List.last() |> String.trim_trailing("Live") |> String.downcase()
end
