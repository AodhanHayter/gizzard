defmodule Gizzard.TestApp.AsyncLive do
  @moduledoc false
  # `assign_async`, once succeeding and once failing with a reason that must not reach the browser.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign_async(:items, fn ->
       Process.sleep(300)
       {:ok, %{items: ["tea", "milk"]}}
     end)
     |> assign_async(:broken, fn -> {:error, "SECRET-reason"} end)}
  end

  def render(assigns) do
    ~H"""
    <.async_list id="items" items={@items} />
    <.async_list id="broken" items={@broken} />
    """
  end
end
