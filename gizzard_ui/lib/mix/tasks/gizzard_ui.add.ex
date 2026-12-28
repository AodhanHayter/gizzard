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

  **A file that exists is kept as it is**, so run it again to add another component. Where it cannot change a file, it
  prints what to add.

  ## Options

    * `--force` - write the components' files again, also those that you changed
    * `--web` - the web module, if it is not the application's name with `Web`, such as `--web ShopWeb`
  """

  use Mix.Task

  @switches [force: :boolean, web: :string]
  @stylesheet "assets/css/app.css"
  @package "assets/package.json"

  @impl true
  def run(args) do
    {options, components} = OptionParser.parse!(args, strict: @switches)
    components = Enum.uniq(components)
    web = options[:web] || Macro.camelize(to_string(Mix.Project.config()[:app])) <> "Web"
    directory = Macro.underscore(web)
    check!(components, web, directory)

    manual =
      copy(components, web, directory, options[:force] == true) ++
        change("lib/#{directory}.ex", import_lines(components, web), fn content ->
          GizzardUI.imports(content, web, GizzardUI.modules(components, web))
        end) ++
        change(@stylesheet, stylesheet_lines(), &GizzardUI.stylesheet/1) ++
        install()

    # In a run of its own, which compiles what was written.
    installed? = not List.keymember?(manual, :install, 0)
    if installed?, do: types!()
    report(components, manual, installed?)
  end

  defp check!(components, web, directory) do
    known = GizzardUI.components()

    cond do
      Mix.Project.umbrella?() ->
        refuse!("run this in the application of the umbrella that has the islands")

      components == [] ->
        refuse!("name a component: #{Enum.join(known, ", ")}")

      unknown = Enum.find(components, &(&1 not in known)) ->
        refuse!("there is no component #{inspect(unknown)}. There are: #{Enum.join(known, ", ")}")

      not File.exists?("lib/#{directory}.ex") ->
        refuse!("there is no lib/#{directory}.ex. Name your web module with --web")

      not (File.exists?(@package) and File.read!(@package) =~ ~s|"gizzard"|) ->
        refuse!("#{@package} does not have Gizzard. Run mix igniter.install gizzard first")

      true ->
        translates!(components, web)
    end
  end

  # The fields show their errors with it.
  defp translates!(["dialog"], _web), do: :ok

  defp translates!(_components, web) do
    Mix.Task.run("compile")
    module = Module.concat(web, "CoreComponents")

    if not (Code.ensure_loaded?(module) and function_exported?(module, :translate_error, 1)) do
      refuse!("#{inspect(module)} has no translate_error/1, as mix phx.new writes it. Add one")
    end
  end

  @spec refuse!(String.t()) :: no_return()
  defp refuse!(message), do: Mix.raise("gizzard_ui: #{message}. Nothing was written.")

  defp copy(components, web, directory, force?) do
    for {template, path} <- GizzardUI.files(components, directory) do
      content = GizzardUI.render(template, web)

      cond do
        not File.exists?(path) -> write(path, content, "wrote")
        File.read!(path) == content -> :ok
        force? -> write(path, content, "wrote again")
        true -> Mix.shell().info("kept #{path}, which differs. --force writes it again")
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
      _ -> [{path, "Add to #{path}:\n\n#{indent(lines)}"}]
    end
  end

  defp import_lines(components, web),
    do: components |> GizzardUI.modules(web) |> Enum.map_join("\n", &"import #{&1}")

  defp stylesheet_lines do
    """
    /* above every other line */
    @import "@ui-sdk/core/layer.css";
    /* after Tailwind, if you have it. Without Tailwind, leave out layer(components) */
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

  defp indent(text), do: text |> String.split("\n") |> Enum.map_join("\n", &"    #{&1}")
end
