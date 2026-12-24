defmodule Mix.Tasks.Gizzard.List do
  @shortdoc "Lists the island declarations"

  @moduledoc """
  Prints what `Gizzard.Info.islands/1` returns for this project.

      $ mix gizzard.list
      $ mix gizzard.list --json

  `--json` prints an array of islands, each with its `name`, `module`, `file`, `line`, `component`, `ssr`,
  `schema`, `doc` and `props`; each prop has its `name`, declared `type`, `typescript` type, `key`, `line` and
  `doc`.
  """

  use Mix.Task

  alias Gizzard.Info
  alias Gizzard.Island
  alias Gizzard.TypeScript

  @recursive true

  @impl true
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: [json: :boolean])

    if options[:json] do
      islands = quietly(&compile/0)
      Mix.shell().info(JSON.encode!(Enum.map(islands, &data/1)))
    else
      Mix.shell().info(Enum.map_join(compile(), "\n", &text/1))
    end
  end

  defp compile do
    Mix.Task.run("compile")
    Info.islands(Mix.Project.config()[:app])
  end

  # Compiling must not print among the JSON.
  defp quietly(fun) do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Quiet)

    try do
      fun.()
    after
      Mix.shell(shell)
    end
  end

  defp text(island) do
    props =
      Enum.map_join(island.props, &"  #{&1.name}: #{inspect(&1.type, limit: :infinity)}\n")

    "<.#{island.name}>  #{inspect(island.module)}  #{island.file}:#{island.line}\n" <>
      "  #{island.component}\n" <> props
  end

  defp data(island) do
    %{
      name: island.name,
      module: inspect(island.module),
      file: island.file,
      line: island.line,
      component: island.component,
      ssr: island.ssr,
      schema: Island.schema(island),
      doc: island.doc,
      props: Enum.map(island.props, &prop/1)
    }
  end

  defp prop(prop) do
    %{
      name: prop.name,
      type: inspect(prop.type, limit: :infinity),
      typescript: TypeScript.type(prop.type),
      key: prop.key,
      line: prop.line,
      doc: prop.doc
    }
  end
end
