# region: module
defmodule DemoWeb.Islands do
  @moduledoc "The islands of this application: SolidJS components in `assets/solid/`."
  use Gizzard

  # endregion

  alias Demo.Shop.LineItem

  # region: module
  # region: hello
  @doc "A greeting with a button. Renders assets/solid/Hello.tsx."
  attr :name, :string, required: true
  solid :hello
  # endregion
  # endregion

  # region: nav
  @doc "The links between the pages. Renders assets/solid/NavBar.tsx."
  attr :current, :string, required: true
  solid :nav_bar
  # endregion

  # region: cart
  @doc "The shopping cart. Renders assets/solid/Cart.tsx."
  attr :items, {:list, {LineItem, [:id, :name, :qty, :price]}}, required: true
  attr :currency, :string, values: ~w(EUR USD), default: "EUR"
  event :remove, %{id: :string}
  event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
  push :highlight, %{id: :string}
  solid :cart
  # endregion

  # region: feed
  @doc "The activity feed. Renders assets/solid/Feed.tsx."
  attr :activity, {:stream, %{id: :string, text: :string}}, required: true
  solid :feed
  # endregion

  # region: panel
  @doc "A panel that folds. Renders assets/solid/Panel.tsx."
  attr :title, :string, required: true
  slot :inner_block, required: true
  slot :footer
  solid :panel
  # endregion

  # region: signup
  # A field typed {:write_only, type} is submitted and never sent back to the browser.
  @signup %{email: :string, password: {:write_only, :string}, guests: {:list, %{name: :string}}}

  @doc "A signup form, for an Ecto changeset or an AshPhoenix form. Renders assets/solid/Signup.tsx."
  attr :form, {:form, @signup}, required: true
  attr :photos, :upload, required: true
  event :cancel, %{ref: :string}
  solid :signup
  # endregion

  # region: module
end

# endregion
