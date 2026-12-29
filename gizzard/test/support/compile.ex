defmodule Gizzard.TestApp.Compile do
  @moduledoc false
  # Compiles source files as a project would and returns what the compiler printed. Each call gets its own
  # directory under tmp/ and its own module namespace, which the sources write as `NS`. The names repeat from
  # one run to the next, so a directory is emptied before it is used and removed after.

  import ExUnit.CaptureIO

  # An Ash resource or a schema derives `Inspect`, which a test compiles after the protocols were consolidated.
  # A project compiles them before.
  @consolidated ~r/ *warning: the Inspect protocol has already been consolidated.*?\(module\)/s

  @doc """
  The directory of an npm package. npm shares it with the rest of the repository in the root, but puts a version that
  `GIZZARD_DEPS=oldest` asks for in the library's own directory.
  """
  def npm(name) do
    ["node_modules", "../node_modules"]
    |> Enum.map(&Path.expand(Path.join(&1, name)))
    |> Enum.find(&File.exists?/1) ||
      raise "#{name} is missing. Run `npm ci` in the repository before `mix test`."
  end

  @doc """
  Type-checks `files`, components beside a `gizzard.gen.ts`, with this repository's `tsconfig.json`. Returns
  what `tsc` printed and its status. Needs `npm ci`.
  """
  def type_check(files) do
    tsc = npm(".bin/tsc")
    directory = "tmp/tsc/#{System.unique_integer([:positive])}"
    config = ~s({ "extends": "../../../tsconfig.json", "include": ["**/*.ts", "**/*.tsx"] })

    write(directory, [{"tsconfig.json", config} | files])

    try do
      System.cmd(tsc, ["-p", Path.join(directory, "tsconfig.json"), "--pretty", "false"])
    after
      File.rm_rf!(directory)
    end
  end

  @doc "Compiles the `.ex` files of `files`, with the others (components) written beside them."
  def compile(files), do: files |> build() |> elem(1)

  @doc "As `compile/1`, for sources that print nothing. Returns the module that `NS` names."
  def load!(files) do
    {namespace, output} = build(files)
    "" = output |> String.replace(@consolidated, "") |> String.trim()
    Module.concat([namespace])
  end

  defp build(files) do
    namespace = "GizzardCompiled#{System.unique_integer([:positive])}"
    directory = Path.join("tmp/compiled", namespace)

    files = for {path, source} <- files, do: {path, String.replace(source, "NS", namespace)}
    sources = write(directory, files)

    {result, output} =
      as_a_project_compiles(fn ->
        with_io(:stderr, fn ->
          sources
          |> Enum.filter(&String.ends_with?(&1, ".ex"))
          |> Kernel.ParallelCompiler.compile_to_path(Path.join(directory, "ebin"),
            return_diagnostics: true
          )
        end)
      end)

    # A module is otherwise loaded on first use, from a directory that is removed below.
    with {:ok, modules, _warnings} <- result, do: Enum.each(modules, &Code.ensure_loaded!/1)

    output =
      output
      |> String.replace(~r/\e\[[0-9;]*m/, "")
      |> String.replace(directory <> "/", "")
      |> String.replace(namespace, "NS")
      |> String.trim()

    File.rm_rf!(directory)
    {namespace, output}
  end

  defp write(directory, files) do
    File.rm_rf!(directory)

    for {path, content} <- files do
      path = Path.join(directory, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
      path
    end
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
