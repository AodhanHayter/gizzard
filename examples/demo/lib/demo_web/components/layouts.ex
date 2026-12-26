defmodule DemoWeb.Layouts do
  @moduledoc "The root layout."
  use DemoWeb, :html

  embed_templates "layouts/*"
end
