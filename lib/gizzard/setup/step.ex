defmodule Gizzard.Setup.Step do
  @moduledoc false
  # One thing that a file must hold. `present?` says that it does. `edit` puts it there, and is `nil` where the file
  # does not have the text that the edit expects. `where` and `line` tell a person how to add it by hand. `unclear`
  # says why a step that was not found may still be done, in a way that the text does not show.

  @enforce_keys [:present?, :where, :line]
  defstruct [:present?, :where, :line, edit: nil, unclear: nil]

  @type edit :: {at :: non_neg_integer(), replaced :: non_neg_integer(), text :: String.t()}
  @type t :: %__MODULE__{
          present?: boolean(),
          where: String.t(),
          line: String.t(),
          edit: edit() | nil,
          unclear: String.t() | nil
        }

  @doc """
  Applies every missing step, or none. A file is never changed in part: if one step has no edit, the answer is
  `{:manual, missing}` and the content stays as it is.
  """
  @spec apply([t()], binary()) :: {:ok, binary()} | {:manual, [t()]}
  def apply(steps, content) do
    missing = Enum.reject(steps, & &1.present?)

    if Enum.all?(missing, & &1.edit) do
      {:ok, splice(content, Enum.map(missing, & &1.edit))}
    else
      {:manual, missing}
    end
  end

  # From the end, so that the positions of the earlier edits stay true. Texts for one position keep their order.
  defp splice(content, edits) do
    edits
    |> Enum.group_by(fn {at, replaced, _} -> {at, replaced} end, fn {_, _, text} -> text end)
    |> Enum.sort(:desc)
    |> Enum.reduce(content, fn {{at, replaced}, texts}, content ->
      before = binary_part(content, 0, at)
      rest = binary_part(content, at + replaced, byte_size(content) - at - replaced)
      IO.iodata_to_binary([before, texts, rest])
    end)
  end

  @doc "The missing steps as numbered instructions."
  @spec instructions([t()]) :: String.t()
  def instructions(missing) do
    missing
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {step, number} ->
      {first, rest} = String.split_at(step.where, 1)
      unless_there = if step.unclear, do: ", unless it is there: #{step.unclear}", else: ""

      "  #{number}. #{String.upcase(first)}#{rest}#{unless_there}:\n\n       #{step.line}\n"
    end)
  end
end
