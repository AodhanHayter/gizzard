defmodule Gizzard.Shapes do
  @moduledoc false
  # Applications of different shapes, and `mix gizzard.install` on them in memory: what `mix phx.new` writes, changed
  # as a person changes it. Nothing is downloaded and no task runs. `test/install/` does that, for a few shapes.

  import ExUnit.Assertions

  alias Mix.Tasks.Phx.New

  @doc "The text files of a new application, from the generator that `mix.lock` names."
  @spec new([String.t()]) :: %{Path.t() => String.t()}
  def new(arguments \\ []) do
    directory = scratch!("phx_new")
    app = Path.join(directory, "my_app")

    ExUnit.CaptureIO.capture_io(fn ->
      New.run([app, "--no-version-check", "--no-install"] ++ arguments)
    end)

    files =
      for path <- Path.wildcard(Path.join(app, "**"), match_dot: true),
          relative = Path.relative_to(path, app),
          not String.starts_with?(relative, ".git/"),
          File.regular?(path),
          content = File.read!(path),
          String.valid?(content),
          into: %{},
          do: {relative, content}

    File.rm_rf!(directory)
    # As `mix igniter.install gizzard` leaves it before it runs the installer.
    replace(
      files,
      "mix.exs",
      "      {:phoenix, ",
      ~s|      {:phoenix_vite, "~> 0.6"},\n      {:gizzard, "~> 0.1"},\n      {:phoenix, |
    )
  end

  @doc "Replaces `from`, which the file must hold."
  def replace(files, path, from, to) do
    content = Map.fetch!(files, path)
    changed = String.replace(content, from, to)
    assert changed != content, "#{path} does not hold #{inspect(from)}:\n#{content}"
    Map.put(files, path, changed)
  end

  @doc """
  Runs an installer. `issues` is `[]` where it finished. `files` is the application afterwards, `changed` the paths
  that differ, and each message is on one line.
  """
  def install(files, arguments \\ [], task \\ "gizzard.install"),
    do: keeping_env(fn -> run(files, arguments, task) end)

  defp run(files, arguments, task) do
    igniter =
      [app_name: :my_app, files: files]
      |> Igniter.Test.test_project()
      |> Igniter.compose_task(task, arguments)

    # `Igniter.Test` adds what `mix new` writes and `mix phx.new` does not.
    before = Map.new(files)

    case Igniter.Test.apply_igniter(igniter) do
      {:ok, applied, %{warnings: warnings, notices: notices, tasks: tasks}} ->
        after_files =
          applied.assigns.test_files
          |> Map.drop(Map.keys(igniter.assigns.test_files) -- Map.keys(before))
          |> Map.new()

        %{
          files: after_files,
          changed: changed(before, after_files),
          issues: [],
          warnings: Enum.sort(warnings),
          notices: Enum.reverse(notices),
          tasks: tasks
        }

      {:error, issues} ->
        %{files: before, changed: [], issues: issues, warnings: [], notices: [], tasks: []}
    end
  end

  # Igniter evaluates the application's `config/config.exs` into this VM. Before 0.8.4 it puts back what it changed and
  # leaves what it added, such as `:translate_error`, for the tests that run next.
  defp keeping_env(fun) do
    before =
      for {app, _, _} <- Application.loaded_applications(),
          do: {app, Application.get_all_env(app)}

    result = fun.()

    for {app, env} <- before,
        {key, _} <- Application.get_all_env(app),
        not Keyword.has_key?(env, key),
        do: Application.delete_env(app, key)

    result
  end

  defp changed(before, after_files) do
    for path <- Map.keys(Map.merge(before, after_files)),
        before[path] != after_files[path],
        do: path
  end

  @doc "Fails unless Node can parse each JavaScript or TypeScript file that is not `before` it was."
  def assert_parses(files, before \\ %{}) do
    directory = scratch!("javascript")

    paths =
      for {path, content} <- files,
          Path.extname(path) in ~w(.js .mjs .ts .mts),
          before[path] != content,
          not checked?({Path.extname(path), content}) do
        # Node reads a module by its extension.
        kind = if Path.extname(path) in ~w(.ts .mts), do: ".mts", else: ".mjs"
        copy = Path.join(directory, String.replace(path, "/", "__") <> kind)
        File.write!(copy, content)
        copy
      end

    paths
    |> Task.async_stream(&{&1, System.cmd("node", ["--check", &1], stderr_to_stdout: true)})
    |> Enum.each(fn {:ok, {path, {output, status}}} ->
      assert status == 0, "#{output}\n#{File.read!(path)}"
      checked!({Path.extname(path), File.read!(path)})
    end)

    File.rm_rf!(directory)
    paths != []
  end

  @doc """
  Fails unless the application's modules compile without a warning, and its configuration can be read. The modules
  are taken away again, since every shape has the same names.
  """
  def assert_compiles(files) do
    elixir = Map.filter(files, fn {path, _} -> path =~ ~r{^(lib|config)/|^mix\.exs$} end)
    unless checked?(elixir), do: compile!(files)
    checked!(elixir)
  end

  defp compile!(files) do
    directory = write!(files)

    for env <- [:dev, :test, :prod] do
      Config.Reader.read!(Path.join(directory, "config/config.exs"), env: env)
    end

    Code.string_to_quoted!(files["mix.exs"])

    {result, errors} =
      ExUnit.CaptureIO.with_io(:stderr, fn ->
        directory
        |> Path.join("lib/**/*.ex")
        |> Path.wildcard()
        # These need packages that this repository has not, and no installer changes them.
        |> Enum.reject(&(Path.basename(&1) in ~w(telemetry.ex application.ex)))
        |> Kernel.ParallelCompiler.compile(return_diagnostics: true)
      end)

    File.rm_rf!(directory)

    # Those of a failed compilation too, or the next one redefines them.
    for {module, _} <- :code.all_loaded(), inspect(module) =~ ~r/^MyApp(?:Web)?\b/ do
      :code.delete(module)
      :code.purge(module)
    end

    case result do
      {:ok, _modules, %{compile_warnings: compile, runtime_warnings: runtime}} ->
        # The component is in the scratch directory, which is not where this runs.
        warnings = Enum.reject(compile ++ runtime, &(&1.message =~ "GZ101"))
        assert warnings == [], errors

      {:error, _, _} ->
        flunk(errors)
    end
  end

  # Many shapes end in the same files, and what passed once is not checked again.
  defp checked?(content), do: :persistent_term.get(check(content), false)
  defp checked!(content), do: :persistent_term.put(check(content), true)

  defp check(content),
    do: {__MODULE__, :erlang.md5(:erlang.term_to_binary(content, [:deterministic]))}

  @doc "Runs `fun` in the root of an application with these files. The whole VM is there meanwhile."
  def in_app(files, fun) do
    directory = write!(files)

    try do
      keeping_env(fn -> File.cd!(directory, fun) end)
    after
      File.rm_rf!(directory)
    end
  end

  defp write!(files) do
    directory = scratch!("application")

    for {path, content} <- files do
      File.mkdir_p!(Path.dirname(Path.join(directory, path)))
      File.write!(Path.join(directory, path), content)
    end

    directory
  end

  @doc "A new directory of this run, under the system's temporary directory."
  def scratch!(name) do
    path =
      Path.join(
        System.tmp_dir!(),
        "gizzard_shape_#{name}_#{System.pid()}_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(path)
    path
  end
end
