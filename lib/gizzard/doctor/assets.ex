defmodule Gizzard.Doctor.Assets do
  @moduledoc false
  # What the files of `assets/` hold. Nothing here is run, and each line says which file it read.

  alias Gizzard.Doctor.Check
  alias Gizzard.Setup.Entry
  alias Gizzard.Setup.JsonFiles
  alias Gizzard.Setup.ViteConfig

  @spec checks() :: [Check.t()]
  def checks, do: [vite(), jsx()] ++ entry()

  defp vite do
    path =
      Enum.find(
        for(extension <- ~w(mjs js ts mts cjs), do: "assets/vite.config.#{extension}"),
        &File.regular?/1
      )

    with path when is_binary(path) <- path,
         steps = ViteConfig.steps(File.read!(path)),
         true <- Enum.all?(steps, & &1.present?) do
      Check.ok("GZ807", "the Vite configuration has gizzard(solid)", read: path)
    else
      nil ->
        Check.fail(
          "GZ807",
          "there is no assets/vite.config file",
          "Run mix igniter.install gizzard, which sets Vite up."
        )

      false ->
        Check.fail(
          "GZ807",
          "the Vite configuration does not have gizzard(solid)",
          ~s|Add `import solid from "@solidjs/vite-plugin";`, `import gizzard from "gizzard/vite";` and | <>
            "gizzard(solid) in plugins.",
          file: path,
          line: Check.line(File.read!(path), ~r/\bplugins\s*:/),
          read: path
        )
    end
  end

  defp jsx do
    path = "assets/tsconfig.json"

    content =
      case File.read(path) do
        {:ok, content} -> content
        _ -> nil
      end

    Check.that(
      content != nil and jsx_source(content) == "@solidjs/web",
      "GZ808",
      {"tsconfig.json has Solid's jsxImportSource",
       "tsconfig.json does not have Solid's jsxImportSource",
       ~s|Add "jsx": "preserve" and "jsxImportSource": "@solidjs/web" to compilerOptions.|},
      file: path,
      read: path,
      line: Check.line(content, ~r/compilerOptions/)
    )
  end

  # TypeScript reads comments, so comments are left out before the content is read as JSON.
  defp jsx_source(content) do
    content = Regex.replace(~r/^\s*\/\/.*$/m, content, "")

    case JsonFiles.decode(content) do
      {:ok, config} ->
        config |> JsonFiles.get("compilerOptions") |> JsonFiles.get("jsxImportSource")

      :error ->
        nil
    end
  end

  @entry_messages [
    {"GZ809", "imports the island hooks", "does not import the island hooks"},
    {"GZ810", "gives the hooks to the LiveSocket",
     "does not give the island hooks to the LiveSocket"},
    {"GZ811", "waits for the islands before it connects", "connects before islands hydrate"}
  ]

  defp entry do
    case Enum.find(["assets/js/app.js", "assets/js/app.ts"], &File.regular?/1) do
      nil ->
        [
          Check.fail(
            "GZ809",
            "there is no assets/js/app.js",
            "Add the entry file that connects the LiveSocket."
          )
        ]

      path ->
        content = File.read!(path)

        content
        |> Entry.steps()
        |> Enum.zip(@entry_messages)
        |> Enum.map(fn {step, {code, good, bad}} ->
          Check.that(
            step.present?,
            code,
            {"#{path} #{good}", "#{path} #{bad}", "Add #{step.where}: #{step.line}"},
            file: path,
            read: path,
            line: if(!step.present?, do: Check.line(content, ~r/new\s+LiveSocket|\.connect\(/))
          )
        end)
    end
  end
end
