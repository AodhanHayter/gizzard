defmodule Mix.Tasks.Compile.Gizzard do
  @shortdoc "Keeps gizzard.gen.ts in step with the island declarations"

  @moduledoc """
  The Mix compiler that keeps `assets/solid/gizzard.gen.ts` in step with the island declarations.

      def project do
        [compilers: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard], ...]
      end

  In the `:dev` environment it writes the file, and only when its content changes, so that Vite does not
  reload for nothing. In any other environment it writes nothing and warns `GZ201` if the file is stale, which
  fails the build under `--warnings-as-errors`.

  It reads `assets/`, so a Dockerfile must have `COPY assets assets` before `RUN mix compile`. The one that
  `mix phx.gen.release --docker` writes has it after.

  An island declared under `test/` needs an `assets/solid/` directory of its own there, such as
  `test/support/assets/solid/`. In the project's own directory it would be in the file of the test environment
  and in no other's.
  """

  use Mix.Task.Compiler

  alias Gizzard.Info
  alias Gizzard.TypeScript.Stale
  alias Mix.Task.Compiler

  # In an umbrella, in each application. Mix runs any other compiler in the root, which has no modules.
  @recursive true

  @impl true
  def run(args) do
    # `mix gizzard.types` compiles first and then reads the files itself.
    cond do
      Process.get(:gizzard_no_write) ->
        {:noop, []}

      after_elixir?() ->
        generate(args, {:noop, []})

      true ->
        Compiler.after_compiler(:elixir, &generate(args, &1))
        {:noop, []}
    end
  end

  # Listed before `:elixir`, as LiveView's compiler is, this waits for the modules to be compiled.
  defp after_elixir? do
    compilers = Mix.Project.config()[:compilers] || Mix.compilers()

    case Enum.find_index(compilers, &(&1 == :gizzard)) do
      nil -> true
      index -> index > Enum.find_index(compilers, &(&1 == :elixir))
    end
  end

  defp generate(_args, {:error, diagnostics}), do: {:error, diagnostics}

  defp generate(args, {status, diagnostics}) do
    case {Stale.files(Info.compiled()), Mix.env()} do
      {[], _env} ->
        {status, diagnostics}

      {stale, :dev} ->
        Enum.each(stale, &Stale.write!/1)
        {:ok, diagnostics}

      {stale, _env} ->
        warnings = Enum.map(stale, &warn/1)
        status = if "--warnings-as-errors" in args, do: :error, else: status
        {status, diagnostics ++ warnings}
    end
  end

  defp warn(%{path: path} = stale) do
    message = Stale.message(stale)
    IO.warn(message, [])

    %Compiler.Diagnostic{
      compiler_name: "gizzard",
      details: %{code: "GZ201"},
      file: Path.expand(path),
      message: message,
      position: 0,
      severity: :warning
    }
  end
end
