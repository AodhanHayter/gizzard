defmodule Gizzard.Doctor.Assets do
  @moduledoc false
  # What the files of `assets/` hold. Nothing here is run, and each line says which file it read. Where a file does a
  # thing in a way that the text does not show, the check is a `skip`.

  alias Gizzard.Doctor.Check
  alias Gizzard.Setup.Entry
  alias Gizzard.Setup.JsonFiles
  alias Gizzard.Setup.Static
  alias Gizzard.Setup.ViteConfig

  @by_hand "Compare it with the getting started guide, and open a page with an island."

  @spec checks() :: [Check.t()]
  def checks, do: [vite()] ++ static(vite_config()) ++ [jsx()] ++ entry()

  # Nothing is said where the configuration does not say that a build empties the directory.
  defp static(vite_config) do
    case vite_config && Static.doomed(vite_config) do
      nil ->
        []

      {_, []} ->
        [
          Check.ok(
            "GZ826",
            "each file in priv/static/ is in assets/public/ too, or has a name that a build writes"
          )
        ]

      {:certain, files} ->
        [
          Check.fail(
            "GZ826",
            "the next build with Vite empties priv/static/ and deletes #{named(files)}",
            Static.rescue_them(:certain),
            file: hd(files)
          )
        ]

      {:unclear, files} ->
        [
          Check.skip(
            "GZ826",
            "the next build with Vite empties priv/static/, and whether it writes these again is not known: " <>
              named(files),
            Static.rescue_them(:unclear)
          )
        ]
    end
  end

  defp named(files) do
    {named, more} = Enum.split(files, 20)
    Enum.join(named, ", ") <> if(more == [], do: "", else: " and #{length(more)} more")
  end

  @doc "The content of the Vite configuration, or `nil`."
  @spec vite_config() :: String.t() | nil
  def vite_config do
    path = vite_path()
    path && File.read!(path)
  end

  defp vite_path,
    do: Enum.find(ViteConfig.paths("assets") ++ ViteConfig.paths("."), &File.regular?/1)

  defp vite do
    case vite_path() do
      nil ->
        Check.fail(
          "GZ807",
          "there is no assets/vite.config file",
          "Run mix igniter.install gizzard, which sets Vite up."
        )

      path ->
        content = File.read!(path)

        step(
          "GZ807",
          Enum.reject(ViteConfig.steps(content), & &1.present?),
          {"the Vite configuration has gizzard(solid)",
           "the Vite configuration does not have gizzard(solid)"},
          file: path,
          read: path,
          line: Check.line(content, ~r/\bplugins\b/)
        )
    end
  end

  # One line for the steps that were not found: `skip` if one of them may be there all the same.
  defp step(code, [], {good, _bad}, options),
    do: Check.ok(code, good, Keyword.take(options, [:read]))

  defp step(code, missing, {_good, bad}, options) do
    case Enum.find(missing, & &1.unclear) do
      nil ->
        fix = Enum.map_join(missing, " ", &"Add #{&1.where}: #{&1.line}")
        Check.fail(code, bad, fix, options)

      step ->
        Check.skip(
          code,
          "#{options[:file]} was not understood: #{step.unclear}",
          @by_hand,
          Keyword.take(options, [:read])
        )
    end
  end

  # The components' directory may have a configuration of its own, beside another library's.
  defp jsx do
    case Enum.filter(["assets/solid/tsconfig.json", "assets/tsconfig.json"], &File.regular?/1) do
      [] ->
        Check.skip(
          "GZ808",
          "there is no assets/tsconfig.json, so nothing says how the components are type-checked",
          "Run mix igniter.install gizzard, which writes one."
        )

      [path | _] ->
        content = File.read!(path)
        jsx(path, content, options(content))
    end
  end

  defp jsx(path, content, options) do
    source = JsonFiles.get(options, "jsxImportSource")

    cond do
      source == "@solidjs/web" ->
        Check.ok("GZ808", "tsconfig.json has Solid's jsxImportSource", read: path)

      options == :unclear ->
        Check.skip(
          "GZ808",
          "#{path} was not understood: it is not plain JSON, or it extends or references another file",
          "Look for \"jsxImportSource\": \"@solidjs/web\" in what `npx tsc --showConfig` prints in assets/.",
          read: path
        )

      true ->
        Check.fail(
          "GZ808",
          "tsconfig.json does not have Solid's jsxImportSource",
          ~s|Add "jsx": "preserve" and "jsxImportSource": "@solidjs/web" to compilerOptions.|,
          file: path,
          read: path,
          line: Check.line(content, ~r/compilerOptions/)
        )
    end
  end

  # TypeScript reads comments, so comment lines are left out before the content is read as JSON.
  defp options(content) do
    case JsonFiles.decode(Regex.replace(~r/^\s*\/\/.*$/m, content, "")) do
      {:ok, config} ->
        options = JsonFiles.get(config, "compilerOptions")

        if JsonFiles.get(options, "jsxImportSource") == nil and
             (JsonFiles.get(config, "extends") || JsonFiles.get(config, "references")),
           do: :unclear,
           else: options

      :error ->
        :unclear
    end
  end

  @entry_messages [
    {"GZ809", "imports the island hooks", "does not import the island hooks"},
    {"GZ810", "gives the hooks to the LiveSocket",
     "does not give the island hooks to the LiveSocket"},
    {"GZ811", "waits for the islands before it connects", "connects before islands hydrate"}
  ]

  defp entry do
    path = Enum.find(["assets/js/app.js", "assets/js/app.ts"], &File.regular?/1)
    elsewhere = Enum.find(scripts(), &(&1 != path and Entry.registry?(File.read!(&1))))

    case {path, elsewhere} do
      {nil, nil} ->
        [
          Check.fail(
            "GZ809",
            "there is no assets/js/app.js, and no file of assets/ imports the island hooks",
            "Add the entry file that connects the LiveSocket, as the getting started guide shows."
          )
        ]

      {nil, other} ->
        [
          Check.skip(
            "GZ809",
            "there is no assets/js/app.js. #{other} imports the island hooks, and was not checked",
            @by_hand
          )
        ]

      {path, elsewhere} ->
        entry(path, File.read!(path), elsewhere)
    end
  end

  defp entry(path, content, elsewhere) do
    line = Check.line(content, ~r/new\s+LiveSocket|\.connect\(/)

    for {step, {code, good, bad}} <-
          Enum.zip(Entry.steps(content, elsewhere: elsewhere), @entry_messages) do
      missing = if step.present?, do: [], else: [step]
      messages = {"#{path} #{good}", "#{path} #{bad}"}
      step(code, missing, messages, file: path, read: path, line: line)
    end
  end

  # The application's own scripts, without the generated file and what it did not write.
  defp scripts do
    for directory <- Path.wildcard("assets/*"),
        Path.basename(directory) not in ~w(node_modules vendor public),
        path <- [directory | Path.wildcard(Path.join(directory, "**/*"))],
        Path.extname(path) in ~w(.js .mjs .jsx .ts .mts .tsx),
        not (path =~ ~r/gizzard\.gen\.|\/node_modules\//),
        File.regular?(path),
        do: path
  end
end
