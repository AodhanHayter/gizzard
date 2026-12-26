defmodule DemoWeb.HelloLive do
  @moduledoc "A page with the example island of `mix gizzard.install`. Delete it when you have your own."
  use DemoWeb, :live_view

  def mount(_params, _session, socket), do: {:ok, assign(socket, name: "Gizzard")}

  def render(assigns) do
    ~H"""
    <.hello name={@name} />
    """
  end
end
