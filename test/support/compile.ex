defmodule Gizzard.TestApp.Compile do
  @moduledoc false
  # Compiles source files as a project would and returns what the compiler printed. Each call gets its own
  # directory under tmp/ and its own module namespace, which the sources write as `NS`.

  import ExUnit.CaptureIO

  @doc "Compiles the `.ex` files of `files`, with the others (components) written beside them."
  def compile(files), do: files |> build() |> elem(1)

  @doc "As `compile/1`, for sources that print nothing. Returns the module that `NS` names."
  def load!(files) do
    {namespace, ""} = build(files)
    Module.concat([namespace])
  end

  defp build(files) do
    namespace = "GizzardCompiled#{System.unique_integer([:positive])}"
    directory = Path.join("tmp/compiled", namespace)

    sources =
      for {path, source} <- files do
        path = Path.join(directory, path)
        File.mkdir_p!(Path.dirname(path))
        File.write!(path, String.replace(source, "NS", namespace))
        path
      end

    output =
      as_a_project_compiles(fn ->
        capture_io(:stderr, fn ->
          sources
          |> Enum.filter(&String.ends_with?(&1, ".ex"))
          |> Kernel.ParallelCompiler.compile_to_path(Path.join(directory, "ebin"),
            return_diagnostics: true
          )
        end)
      end)

    output =
      output
      |> String.replace(~r/\e\[[0-9;]*m/, "")
      |> String.replace(directory <> "/", "")
      |> String.replace(namespace, "NS")
      |> String.trim()

    {namespace, output}
  end

  # `mix test` compiles without debug information or inferred signatures, which moves some error locations.
  defp as_a_project_compiles(fun) do
    options = [debug_info: true, infer_signatures: [:elixir]]
    previous = Enum.map(options, fn {key, _} -> {key, Code.get_compiler_option(key)} end)
    Enum.each(options, fn {key, value} -> Code.put_compiler_option(key, value) end)

    try do
      fun.()
    after
      Enum.each(previous, fn {key, value} -> Code.put_compiler_option(key, value) end)
    end
  end
end
