defmodule Mix.Tasks.Gizzard.Gen.Island do
  @shortdoc "Declares an island and writes its component"

  @moduledoc """
  Declares an island in the application's islands module, writes a component for it in `assets/solid/`, and writes
  `gizzard.gen.ts` again.

      $ mix gizzard.gen.island price_tag label:string cents:integer note:nullable:string tags:list:string

  Each attribute is `name:type`. The types are string, boolean, integer, float, atom, date, time, datetime,
  naive_datetime, decimal, uri, map, list and any, and `list:type`, `map:type` and `nullable:type` of them. A
  nullable attribute has `default: nil`, and every other one is required. Declare a stream, a form, an upload, a
  struct, a map of fields, an event or a push in the module by hand.

  It refuses a name that an island, a function of the module, `Phoenix.Component`, your `CoreComponents` or Elixir's
  `Kernel` already has, and a component file that exists. Nothing is written when it refuses.

  ## Options

  * `--module` - the module that declares the island. By default, the only module of the application that
    `use Gizzard`, or else the only one whose name ends in `Islands`.
  """

  use Mix.Task

  alias Gizzard.Generator
  alias Gizzard.Info

  @switches [module: :string]

  @impl Mix.Task
  def run(args) do
    {options, positional} = OptionParser.parse!(args, strict: @switches)
    {name, attrs} = arguments(positional)

    Mix.Task.run("compile")
    module = islands_module(options[:module])
    directory = directory(module)
    component = Path.join(directory, Macro.camelize(name) <> ".tsx")
    free!(name, module, component)

    file = Path.relative_to_cwd(to_string(module.module_info(:compile)[:source]))
    declaration = Generator.declaration(name, attrs, component)

    source =
      case Generator.insert(File.read!(file), module, declaration) do
        {:ok, source} -> source
        :error -> raise!("GZ903", "#{file} does not define #{inspect(module)} with a do block")
      end

    File.write!(file, source)
    File.mkdir_p!(directory)
    File.write!(component, Generator.component(name, attrs))

    # In a run of its own, which compiles the module again.
    if Mix.shell().cmd("mix gizzard.types") != 0 do
      Mix.raise(
        "gizzard GZ904: `mix gizzard.types` failed, and its output is above. <.#{name}> was declared in #{file} and " <>
          "#{component} was written, but gizzard.gen.ts was not, so the component has no props type yet. Fix what " <>
          "the output says and run `mix gizzard.types`, or remove the two."
      )
    end

    Mix.shell().info("""
    Declared <.#{name}> in #{file} and wrote #{component}.
    Use it where #{inspect(module)} is imported:

        <.#{name}#{Enum.map_join(attrs, fn {attr, _} -> " #{attr}={@#{attr}}" end)} />
    """)
  end

  defp arguments([name | attrs]) do
    name = ok!(Generator.island(name))
    attrs = Enum.map(attrs, &ok!(Generator.attribute(&1)))

    case attrs -- Enum.uniq_by(attrs, &elem(&1, 0)) do
      [] -> {name, attrs}
      [{twice, _} | _] -> raise!("GZ901", "the attribute #{inspect(twice)} is given twice")
    end
  end

  defp arguments([]) do
    raise!("GZ901", "no name was given. Write mix gizzard.gen.island price_tag label:string")
  end

  defp ok!({:ok, value}), do: value
  defp ok!({:error, message}), do: raise!("GZ901", message)

  @spec raise!(String.t(), String.t()) :: no_return()
  defp raise!(code, message), do: Mix.raise("gizzard #{code}: #{message}. Nothing was written.")

  defp declaration_modules do
    path = Mix.Project.compile_path()
    Code.prepend_path(path)

    for beam <- Path.wildcard(Path.join(path, "*.beam")),
        module = beam |> Path.basename(".beam") |> String.to_atom(),
        Code.ensure_loaded?(module) and function_exported?(module, :__gizzard__, 0),
        do: module
  end

  defp islands_module(nil) do
    modules = declaration_modules()

    case {modules, Enum.filter(modules, &(&1 |> Module.split() |> List.last() =~ "Islands"))} do
      {[module], _} ->
        module

      {_, [module]} ->
        module

      {[], _} ->
        raise!(
          "GZ903",
          "no module of this application does `use Gizzard`. Run mix gizzard.install, or write one"
        )

      {modules, _} ->
        raise!(
          "GZ903",
          "name one of these with --module: #{Enum.map_join(modules, ", ", &inspect/1)}"
        )
    end
  end

  defp islands_module(name) do
    module = Module.concat([name])

    if module in declaration_modules(),
      do: module,
      else: raise!("GZ903", "#{name} is not a module of this application that does `use Gizzard`")
  end

  # Where the module's islands have their components, and `assets/solid` for its first one.
  defp directory(module) do
    case module.__gizzard__() do
      [island | _] -> island.solid_dir
      [] -> "assets/solid"
    end
  end

  defp free!(name, module, component) do
    function = String.to_atom(name)
    taken = Enum.find(Info.compiled(), &(&1.name == function))

    cond do
      taken ->
        raise!("GZ902", "<.#{name}> is already declared, at #{taken.file}:#{taken.line}")

      function_exported?(module, function, 1) ->
        raise!("GZ902", "#{inspect(module)} already has a function #{name}/1")

      other = Enum.find(shared(module), &exports?(&1, function)) ->
        raise!("GZ902", "<.#{name}> would clash with the component of #{inspect(other)}")

      File.exists?(component) ->
        raise!("GZ902", "#{component} already exists")

      true ->
        :ok
    end
  end

  defp exports?(module, function),
    do: function_exported?(module, function, 1) or macro_exported?(module, function, 1)

  # What every view of an application imports beside its islands.
  defp shared(module) do
    core =
      Module.concat(module |> Module.split() |> Enum.drop(-1) |> Enum.concat(["CoreComponents"]))

    Enum.filter(
      [Phoenix.Component, Phoenix.LiveView, Phoenix.HTML, core],
      &Code.ensure_loaded?/1
    )
  end
end
