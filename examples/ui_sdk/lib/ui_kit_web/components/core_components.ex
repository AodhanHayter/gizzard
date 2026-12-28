defmodule UiKitWeb.CoreComponents do
  @moduledoc "What `mix phx.new` writes here, but only what this application uses."

  def translate_error({message, options}) do
    Enum.reduce(options, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end
end
