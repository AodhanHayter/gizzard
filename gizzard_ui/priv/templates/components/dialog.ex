defmodule UiKitWeb.UI.Dialog do
  @moduledoc "A dialog of UI SDK around HEEx."
  use Gizzard

  # region: ui_dialog
  @doc """
  A dialog, which is open while `open` is true. The event `on_close` says that the user closed it: assign false then.
  Renders assets/solid/UiDialog.tsx.

      <.ui_dialog open={@adding} title="Add a guest" on_close="close">...</.ui_dialog>
  """
  attr :open, :boolean, required: true
  attr :title, :string, required: true
  event :close, %{}
  slot :inner_block, required: true
  solid :ui_dialog
  # endregion
end
