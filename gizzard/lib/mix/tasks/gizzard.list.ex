defmodule Mix.Tasks.Gizzard.List do
  @shortdoc "Lists the island declarations"

  @moduledoc """
  Prints what `Gizzard.Info.islands/1` returns for this project.

      $ mix gizzard.list
      $ mix gizzard.list --json

  `--json` prints an array of islands, each with its `name`, `module`, `file`, `line`, `component`, `ssr`,
  `schema`, `doc`, `props`, `slots`, `events` and `pushes`; each prop has its `name`, declared `type`,
  `typescript` type, `key`, `line` and `doc`. Each slot has its `name`, `required`, `line` and `doc`. Each event has its `name`, declared `payload` and `reply`, their `typescript` types,
  `required` and `line`; an event without a reply has `null` for both replies. Each push has its `name`,
  declared `payload`, its `typescript` type and `line`.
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
    props = Enum.map_join(island.props, &"  #{&1.name}: #{declared(&1.type)}\n")

    events =
      Enum.map_join(island.events, fn event ->
        reply = if event.reply, do: ", reply: #{declared(event.reply)}", else: ""
        optional = if event.required, do: "", else: ", required: false"
        "  event #{event.name}: #{declared(event.payload)}#{reply}#{optional}\n"
      end)

    pushes = Enum.map_join(island.pushes, &"  push #{&1.name}: #{declared(&1.payload)}\n")

    slots =
      Enum.map_join(island.slots, fn slot ->
        "  slot #{slot.name}#{if slot.required, do: ", required: true"}\n"
      end)

    "<.#{island.name}>  #{inspect(island.module)}  #{island.file}:#{island.line}\n" <>
      "  #{island.component}\n" <> props <> slots <> events <> pushes
  end

  defp declared(type), do: inspect(type, limit: :infinity)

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
      props: Enum.map(island.props, &prop/1),
      slots: Enum.map(island.slots, &Map.take(&1, [:name, :required, :line, :doc])),
      events: Enum.map(island.events, &event/1),
      pushes: Enum.map(island.pushes, &push/1)
    }
  end

  defp event(event) do
    %{
      name: event.name,
      payload: declared(event.payload),
      reply: event.reply && declared(event.reply),
      typescript: %{
        payload: TypeScript.type(event.payload),
        reply: event.reply && TypeScript.type(event.reply)
      },
      required: event.required,
      line: event.line
    }
  end

  defp push(push) do
    %{
      name: push.name,
      payload: declared(push.payload),
      typescript: TypeScript.type(push.payload),
      line: push.line
    }
  end

  defp prop(prop) do
    %{
      name: prop.name,
      type: declared(prop.type),
      typescript: TypeScript.type(prop.type),
      key: prop.key,
      line: prop.line,
      doc: prop.doc
    }
  end
end
