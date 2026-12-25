defmodule Mix.Tasks.Gizzard.Types do
  @shortdoc "Writes assets/solid/gizzard.gen.ts from the island declarations"

  @moduledoc """
  Writes `assets/solid/gizzard.gen.ts` from the island declarations, in any environment.

      $ mix gizzard.types
      $ mix gizzard.types --check

  `--check` writes nothing. It fails, with the difference, if the file is stale.
  """

  use Mix.Task

  alias Gizzard.Info
  alias Gizzard.TypeScript.Stale

  # In an umbrella, once in each application.
  @recursive true

  @impl true
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: [check: :boolean])
    compile()

    case {Stale.files(Info.compiled()), options[:check]} do
      {[], _check} ->
        Mix.shell().info("The generated TypeScript is up to date.")

      {stale, true} ->
        Mix.raise(Enum.map_join(stale, "\n\n", &"#{Stale.message(&1)}\n\n#{difference(&1)}"))

      {stale, _write} ->
        Enum.each(stale, fn file ->
          Stale.write!(file)
          Mix.shell().info("Wrote #{file.path}")
        end)
    end
  end

  # Without the compiler writing or warning, so that this task decides.
  defp compile do
    Process.put(:gizzard_no_write, true)
    Mix.Task.run("compile")
  after
    Process.delete(:gizzard_no_write)
  end

  # Changed lines with a little context.
  defp difference(%{current: current, content: content}) do
    chunks = List.myers_difference(lines(current || ""), lines(content))

    chunks
    |> Enum.with_index()
    |> Enum.flat_map(fn
      {{:del, lines}, _} -> Enum.map(lines, &("-" <> &1))
      {{:ins, lines}, _} -> Enum.map(lines, &("+" <> &1))
      {{:eq, lines}, index} -> context(lines, index == 0, index == length(chunks) - 1)
    end)
    |> Enum.join("\n")
  end

  defp context(lines, first?, last?) do
    lines = Enum.map(lines, &(" " <> &1))
    head = if first?, do: [], else: Enum.take(lines, 2)
    tail = if last?, do: [], else: Enum.take(lines, -2)

    if length(lines) > length(head) + length(tail), do: head ++ ["..."] ++ tail, else: lines
  end

  defp lines(text), do: String.split(text, "\n")
end
