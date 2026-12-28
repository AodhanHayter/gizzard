defmodule UiKitWeb do
  @moduledoc "What each LiveView imports."

  def live_view do
    quote do
      use Phoenix.LiveView, layout: {UiKitWeb.Layouts, :app}

      import UiKitWeb.Fields
      import UiKitWeb.Islands
    end
  end

  defmacro __using__(which) when is_atom(which), do: apply(__MODULE__, which, [])
end
