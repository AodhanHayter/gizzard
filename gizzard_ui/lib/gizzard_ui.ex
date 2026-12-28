defmodule GizzardUI do
  @moduledoc false
  # What `mix gizzard_ui.add` writes, as functions of what the application's files hold.

  # The version that the templates are tested with. UI SDK is in beta, so it is exact.
  @ui_sdk "0.1.0-beta.26"

  @field [
    {"components/field.ex", :elixir},
    {"solid/ui/option.ts", :solid},
    {"solid/ui/Labelled.tsx", :solid},
    {"solid/ui/HeexField.tsx", :solid}
  ]

  @files %{
    "select" =>
      @field ++
        [
          {"components/select.ex", :elixir},
          {"solid/ui/Select.tsx", :solid},
          {"solid/UiSelect.tsx", :solid}
        ],
    "combobox" =>
      @field ++
        [
          {"components/combobox.ex", :elixir},
          {"solid/ui/Combobox.tsx", :solid},
          {"solid/UiCombobox.tsx", :solid}
        ],
    "dialog" => [{"components/dialog.ex", :elixir}, {"solid/UiDialog.tsx", :solid}]
  }

  @doc "The names that the task takes."
  def components, do: @files |> Map.keys() |> Enum.sort()

  @doc "The npm packages, as `npm install` takes them."
  def packages, do: for(name <- ~w(@ui-sdk/core @ui-sdk/solid), do: "#{name}@#{@ui_sdk}")

  @doc "Each template of the components, with its path in an application whose web directory is `lib/<web>`."
  def files(components, web) do
    components
    |> Enum.flat_map(&Map.fetch!(@files, &1))
    |> Enum.uniq()
    |> Enum.map(fn
      {"components/" <> file = template, :elixir} ->
        {template, "lib/#{web}/components/ui/#{file}"}

      {template, :solid} ->
        {template, "assets/#{template}"}
    end)
  end

  def template_path(template),
    do: Path.join([to_string(:code.priv_dir(:gizzard_ui)), "templates", template])

  @doc "The content of a template for the application whose web module is `web`, such as `\"MyAppWeb\"`."
  def render(template, web) do
    template
    |> template_path()
    |> File.read!()
    |> String.replace("UiKitWeb", web)
    # The marks of the regions that the guide of Gizzard shows.
    |> String.replace(~r{^[ \t]*(?:#|//) (?:region: [\w-]+|endregion)\n}m, "")
    |> String.replace(~r/\n\n(end\n)\z/, "\n\\1")
  end

  @doc """
  The stylesheet with UI SDK's own. `layer.css` comes before Tailwind and `web.css` after it. `:error` if it does not
  import Tailwind on a line of its own.
  """
  def stylesheet(content) do
    layer = ~s|@import "@ui-sdk/core/layer.css";\n|
    look = ~s|@import "@ui-sdk/core/web.css" layer(components);\n|

    cond do
      content =~ "@ui-sdk/core/layer.css" ->
        {:ok, content}

      match =
          Regex.run(~r/^@import\s+["']tailwindcss["'][^\n]*;[ \t]*\n/m, content, return: :index) ->
        [{at, length}] = match
        <<before::binary-size(^at), tailwind::binary-size(^length), rest::binary>> = content
        {:ok, before <> layer <> tailwind <> look <> rest}

      true ->
        :error
    end
  end

  @doc "The modules that views import, for the components."
  def modules(components, web), do: Enum.map(components, &"#{web}.UI.#{Macro.camelize(&1)}")

  @doc """
  The source of the web module with imports of `modules` after the one of the islands, which Gizzard's installer
  writes. `:error` if that is not there once.
  """
  def imports(content, web, modules) do
    missing = Enum.reject(modules, &(content =~ ~r/^\s*import #{Regex.escape(&1)}\b/m))

    case {missing,
          Regex.scan(~r/^([ \t]*)import #{Regex.escape(web)}\.Islands[ \t]*\n/m, content)} do
      {[], _} ->
        {:ok, content}

      {_, [[line, indent]]} ->
        added = Enum.map_join(missing, &"#{indent}import #{&1}\n")
        {:ok, String.replace(content, line, line <> added)}

      _ ->
        :error
    end
  end
end
