defmodule Mix.Tasks.GizzardUi.Add do
  @shortdoc "Copies UI SDK components for Gizzard islands into the application"

  @moduledoc """
  Copies components into the application, which then owns them.

      $ mix gizzard_ui.add select combobox dialog

  The components are `select`, `combobox` and `dialog`. The task

    * writes `lib/my_app_web/components/ui/` and `assets/solid/`,
    * imports the components beside `import MyAppWeb.Islands` in `lib/my_app_web.ex`,
    * imports UI SDK's stylesheets in `assets/css/app.css`,
    * installs `@ui-sdk/core` and `@ui-sdk/solid` with npm, unless `assets/package.json` has them,
    * runs `mix gizzard.types`.

  **It keeps each component that you changed**, so run it again to add another one. Where it cannot change a file, it
  prints what to add. It stops, and writes nothing, where the application has a file or a function of its own in the
  place of one of these.

  ## Options

    * `--force` - write the components' files again, also those that you changed
    * `--web` - the web module, such as `--web ShopWeb`, if `lib/` does not have exactly one `*_web.ex`
  """

  use Mix.Task

  @switches [force: :boolean, web: :string]
  @stylesheet "assets/css/app.css"
  @package "assets/package.json"

  @impl true
  def run(args) do
    {options, components} = OptionParser.parse!(args, strict: @switches)
    components = Enum.uniq(components)
    check!(components)
    {web, directory} = web!(options[:web])
    own!(components, web, directory)

    manual =
      copy(components, web, directory, options[:force] == true) ++
        change("lib/#{directory}.ex", import_lines(components, web, directory), fn content ->
          GizzardUI.imports(content, web, GizzardUI.modules(components, web))
        end) ++
        change(@stylesheet, stylesheet_lines(), &GizzardUI.stylesheet/1) ++
        install()

    # In a run of its own, which compiles what was written.
    installed? = not List.keymember?(manual, :install, 0)
    if installed?, do: types!()
    report(components, manual, installed?)
  end

  defp check!(components) do
    known = GizzardUI.components()

    cond do
      Mix.Project.umbrella?() ->
        refuse!("run this in the application of the umbrella that has the islands")

      components == [] ->
        refuse!("name a component: #{Enum.join(known, ", ")}")

      unknown = Enum.find(components, &(&1 not in known)) ->
        refuse!("there is no component #{inspect(unknown)}. There are: #{Enum.join(known, ", ")}")

      not (File.exists?(@package) and File.read!(@package) =~ ~s|"gizzard"|) ->
        refuse!("#{@package} does not have Gizzard. Run mix igniter.install gizzard first")

      true ->
        :ok
    end
  end

  defp web!(name) do
    case {GizzardUI.web(".", name), name} do
      {{:ok, web, directory}, _} ->
        {web, directory}

      {{:error, []}, nil} ->
        refuse!("no lib/*_web.ex defines a web module. Name yours with --web")

      {{:error, modules}, nil} ->
        refuse!("name one of these with --web: #{Enum.join(modules, ", ")}")

      {{:error, modules}, name} ->
        there = if modules == [], do: "", else: ". There is #{Enum.join(modules, ", ")}"
        refuse!("no file in lib/ defines #{name}#{there}")
    end
  end

  # Refuses to take the place of anything that the application has.
  defp own!(components, web, directory) do
    case GizzardUI.foreign(".", GizzardUI.files(components, directory)) do
      [] ->
        :ok

      paths ->
        refuse!("these are not files of this package. Rename them: #{Enum.join(paths, ", ")}")
    end

    Mix.Task.run("compile")

    # Each view imports these beside the components.
    for module <- [Module.concat(web, "CoreComponents"), Module.concat(web, "Islands")],
        function <- GizzardUI.functions(components),
        exports?(module, function),
        do: refuse!("#{inspect(module)} has a #{function}/1 of its own. Rename it")

    core = Module.concat(web, "CoreComponents")

    # The fields show their errors with it.
    if components != ["dialog"] and not exports?(core, :translate_error) do
      refuse!("#{inspect(core)} has no translate_error/1, as mix phx.new writes it. Add one")
    end
  end

  defp exports?(module, function),
    do: Code.ensure_loaded?(module) and function_exported?(module, function, 1)

  @spec refuse!(String.t()) :: no_return()
  defp refuse!(message), do: Mix.raise("gizzard_ui: #{message}. Nothing was written.")

  defp copy(components, web, directory, force?) do
    for {template, path} <- GizzardUI.files(components, directory) do
      content = GizzardUI.render(template, web)

      cond do
        not File.exists?(path) ->
          write(path, content, "wrote")

        File.read!(path) == content ->
          :ok

        force? ->
          write(path, content, "wrote again")

        true ->
          Mix.shell().info("kept #{path}, which is not as this version writes it. --force does")
      end
    end

    []
  end

  defp write(path, content, verb) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
    Mix.shell().info("#{verb} #{path}")
  end

  # What is left to do by hand, if anything.
  defp change(path, lines, edit) do
    with {:ok, content} <- File.read(path), {:ok, changed} <- edit.(content) do
      if changed != content, do: write(path, changed, "changed")
      []
    else
      _ -> [{path, lines}]
    end
  end

  defp import_lines(components, web, directory) do
    lines = components |> GizzardUI.modules(web) |> Enum.map_join("\n", &"    import #{&1}")

    "Add to lib/#{directory}.ex, in the `quote` that every view gets, such as the one of html_helpers/0, beside " <>
      "`import #{web}.Islands`:\n\n#{lines}"
  end

  defp stylesheet_lines do
    """
    Add to #{@stylesheet}, above every other import:

        @import "@ui-sdk/core/layer.css";

    and below Tailwind, or below any other stylesheet that resets the browser's styles:

        @import "@ui-sdk/core/web.css" layer(components);\
    """
  end

  defp install do
    command = "npm install --save-exact #{Enum.join(GizzardUI.packages(), " ")}"

    other =
      Enum.find(~w(yarn.lock pnpm-lock.yaml bun.lock bun.lockb), &File.exists?("assets/#{&1}"))

    cond do
      File.read!(@package) =~ ~s|"@ui-sdk/solid"| ->
        []

      other ->
        [
          {:install,
           "assets/#{other} is not npm's. Install #{Enum.join(GizzardUI.packages(), " and ")} in assets/"}
        ]

      Mix.shell().cmd(command, cd: "assets") == 0 ->
        []

      true ->
        [{:install, "npm failed, and its output is above. Run in assets/: #{command}"}]
    end
  end

  defp types! do
    if Mix.shell().cmd("mix gizzard.types") != 0 do
      Mix.raise(
        "gizzard_ui: mix gizzard.types failed, and its output is above. The components were written. Fix what it " <>
          "says, and run mix gizzard.types again."
      )
    end
  end

  defp report(components, manual, installed?) do
    Mix.shell().info(
      "\nUse them in HEEx:\n\n" <> Enum.map_join(components, "\n", &"    #{usage(&1)}")
    )

    if manual != [] do
      left = Enum.map_join(manual, "\n\n", &elem(&1, 1))
      last = if installed?, do: "", else: "\n\nThen run mix gizzard.types."
      Mix.shell().info("\nStill to do:\n\n#{left}#{last}")
    end
  end

  defp usage("select"),
    do:
      ~s|<.select_field field={@form[:plan]} label="Plan" options={[%{value: "pro", label: "Pro"}]} />|

  defp usage("combobox"),
    do:
      ~s|<.combobox_field field={@form[:city]} label="City" options={[%{value: "oslo", label: "Oslo"}]} />|

  defp usage("dialog"),
    do: ~s|<.ui_dialog open={@open} title="Title" on_close="close">...</.ui_dialog>|
end
