defmodule GizzardUI do
  @moduledoc false
  # What `mix gizzard_ui.add` writes, and what it asks of the application's files.

  # The version that the templates are tested with. UI SDK is in beta, so it is exact.
  @ui_sdk "0.1.0-beta.26"

  @field ~w(components/field.ex solid/ui/option.ts solid/ui/Labelled.tsx solid/ui/HeexField.tsx)
  @files %{
    "select" => @field ++ ~w(components/select.ex solid/ui/Select.tsx solid/UiSelect.tsx),
    "combobox" => @field ++ ~w(components/combobox.ex solid/ui/Combobox.tsx solid/UiCombobox.tsx),
    "dialog" => ~w(components/dialog.ex solid/UiDialog.tsx)
  }

  # What the other files take from each one. A file without it is not a component of ours, also not a changed one.
  @takes %{
    "components/field.ex" => ["def errors(", "def value(", "def options("],
    "components/select.ex" => ["solid :ui_select", "def select_field("],
    "components/combobox.ex" => ["solid :ui_combobox", "def combobox_field("],
    "components/dialog.ex" => ["solid :ui_dialog"],
    "solid/ui/option.ts" => ["export interface Option"],
    "solid/ui/Labelled.tsx" => ["export function Labelled"],
    "solid/ui/HeexField.tsx" => ["export function HeexField"],
    "solid/ui/Select.tsx" => ["export function OptionSelect"],
    "solid/ui/Combobox.tsx" => ["export function OptionCombobox"],
    "solid/UiSelect.tsx" => ["export default function UiSelect"],
    "solid/UiCombobox.tsx" => ["export default function UiCombobox"],
    "solid/UiDialog.tsx" => ["export default function UiDialog"]
  }

  @functions %{
    "select" => [:ui_select, :select_field],
    "combobox" => [:ui_combobox, :combobox_field],
    "dialog" => [:ui_dialog]
  }

  @doc "The names that the task takes."
  def components, do: @files |> Map.keys() |> Enum.sort()

  @doc "The function components that views import with the components."
  def functions(components), do: Enum.flat_map(components, &Map.fetch!(@functions, &1))

  @doc "The npm packages, as `npm install` takes them."
  def packages, do: for(name <- ~w(@ui-sdk/core @ui-sdk/solid), do: "#{name}@#{@ui_sdk}")

  @doc "Each template of the components, with its path in an application whose web directory is `lib/<web>`."
  def files(components, web) do
    components
    |> Enum.flat_map(&Map.fetch!(@files, &1))
    |> Enum.uniq()
    |> Enum.map(fn
      "components/" <> file = template -> {template, "lib/#{web}/components/ui/#{file}"}
      template -> {template, "assets/#{template}"}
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
  The web module and its directory under `lib/`, read from the files there, because a module such as `GraphQLWeb` can be
  in `graphql_web.ex`. `name` is the module that the user named, if any. An error has the modules to choose from.
  """
  def web(root, name) do
    modules =
      for path <- Path.wildcard(Path.join(root, "lib/*.ex")),
          [_, module] <- [Regex.run(~r/^defmodule\s+([\w.]+)\s+do\b/m, File.read!(path))],
          do: {module, Path.basename(path, ".ex")}

    usual = Enum.filter(modules, fn {_, directory} -> String.ends_with?(directory, "_web") end)
    found = if name, do: Enum.filter(modules, &(elem(&1, 0) == name)), else: usual

    case found do
      [{module, directory}] -> {:ok, module, directory}
      _ -> {:error, usual |> Enum.map(&elem(&1, 0)) |> Enum.sort()}
    end
  end

  @doc "What has the place of one of `files` in the application, and is not that component's file."
  def foreign(root, files) do
    files
    |> Enum.flat_map(fn {template, path} ->
      case place(root, Path.split(path), []) do
        :free -> []
        {:taken, other} -> [other]
        :there -> Enum.reject([path], &ours?(template, Path.join(root, &1)))
      end
    end)
    |> Enum.uniq()
  end

  defp ours?(template, path) do
    content = File.read!(path)
    Enum.all?(Map.fetch!(@takes, template), &String.contains?(content, &1))
  end

  # By the exact names, because a disk that ignores case gives `select.tsx` for `Select.tsx`.
  defp place(_root, [], _above), do: :there

  defp place(root, [name | rest], above) do
    names =
      case File.ls(Path.join([root | above])) do
        {:ok, names} -> names
        _ -> []
      end

    other = Enum.find(names, &(String.downcase(&1) == String.downcase(name)))

    cond do
      name in names -> place(root, rest, above ++ [name])
      other -> {:taken, Path.join(above ++ [other])}
      true -> :free
    end
  end

  @doc """
  The stylesheet with UI SDK's own. `layer.css` comes before Tailwind and `web.css` after it. `:error` if it does not
  import Tailwind on a line of its own.
  """
  def stylesheet(content) do
    code = without_comments(content)
    tailwind = ~r/^@import\s+["']tailwindcss["'][^\n]*;[ \t]*(\r?\n)/m

    case {code =~ "@ui-sdk/core/layer.css", Regex.run(tailwind, code, return: :index)} do
      {true, _} ->
        {:ok, content}

      {false, [{at, length}, {_, ending}]} ->
        <<before::binary-size(^at), line::binary-size(^length), rest::binary>> = content
        break = binary_part(line, length - ending, ending)

        {:ok,
         before <>
           ~s|@import "@ui-sdk/core/layer.css";| <>
           break <>
           line <> ~s|@import "@ui-sdk/core/web.css" layer(components);| <> break <> rest}

      _ ->
        :error
    end
  end

  # With a space for each byte of a comment, so that every other byte keeps its place.
  defp without_comments(css) do
    Regex.replace(~r{"[^"\n]*"|'[^'\n]*'|/\*.*?\*/}s, css, fn
      "/*" <> _ = comment ->
        for <<byte <- comment>>, into: "", do: if(byte == ?\n, do: "\n", else: " ")

      string ->
        string
    end)
  end

  @doc "The modules that views import, for the components."
  def modules(components, web), do: Enum.map(components, &"#{web}.UI.#{Macro.camelize(&1)}")

  @doc """
  The source of the web module with imports of `modules` after the one of the islands, which Gizzard's installer
  writes. `:error` if that is not there once.
  """
  def imports(content, web, modules) do
    missing = Enum.reject(modules, &(content =~ ~r/^\s*import #{Regex.escape(&1)}\b/m))
    islands = ~r/^([ \t]*)import #{Regex.escape(web)}\.Islands[ \t]*(\r?\n)/m

    case {missing, Regex.scan(islands, content)} do
      {[], _} ->
        {:ok, content}

      {_, [[_, indent, break]]} ->
        added = Enum.map_join(missing, &"#{indent}import #{&1}#{break}")
        {:ok, Regex.replace(islands, content, &(&1 <> added))}

      _ ->
        :error
    end
  end
end
