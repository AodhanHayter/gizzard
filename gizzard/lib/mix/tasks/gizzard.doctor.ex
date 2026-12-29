defmodule Mix.Tasks.Gizzard.Doctor do
  @shortdoc "Checks that the application is set up for Gizzard"

  @moduledoc """
  Checks the setup of Gizzard in this application, one line per check, with one fix for each that fails.

      $ mix gizzard.doctor
      $ mix gizzard.doctor --format json

  It exits with status 1 when a check fails. A line says `ok`, `FAIL` or `skip`. `skip` is a check that could not be
  made, such as rendering through Vite while no development server runs: it proves nothing and fails nothing. A line
  that ends in `(read from <file>)` is a check that only reads that file: it does not show that the application
  runs.

  Run it with the development server started, so that it can render an island through Vite, and with
  `MIX_ENV=prod` after a build, to check the production adapter. `config/runtime.exs` is run too, so set the
  environment variables that it reads.

  `--format json` prints an object with `ok` and `checks` on one line, the last of standard output. Mix may print
  its own messages before it, when it has to compile a dependency first. Each check has `code`, `status` (`"ok"`, `"fail"` or
  `"skip"`), `message`, `fix`, `file`, `line` and `read`; those that do not apply are `null`. The codes are listed
  with the others in the codes page, and keep their meaning across releases.
  """

  use Mix.Task

  alias Gizzard.Doctor
  alias Gizzard.Doctor.Check

  @impl Mix.Task
  def run(args) do
    {options, []} = OptionParser.parse!(args, strict: [format: :string])
    format = format(options[:format] || "text")

    if Mix.Project.umbrella?(),
      do:
        Mix.raise(
          "gizzard GZ828: `mix gizzard.doctor` checks one application, and this is the root of an umbrella. Run it " <>
            "in the directory of the web application. `mix gizzard.install` does not support umbrellas yet."
        )

    checks = quietly(&checks/0)
    Mix.shell().info(format.(checks))

    if Enum.any?(checks, &(&1.status == :fail)), do: exit({:shutdown, 1})
  end

  defp format("text"), do: &text/1
  defp format("json"), do: &json/1

  defp format(other),
    do: Mix.raise("gizzard GZ824: --format is text or json, and #{inspect(other)} is neither.")

  # Nothing but the checks on standard output, which a program reads as JSON. The compiler prints some of its errors
  # there, so standard output is standard error's while the checks run.
  defp quietly(fun) do
    shell = Mix.shell()
    leader = Process.group_leader()
    %{level: level} = :logger.get_primary_config()
    Mix.shell(Mix.Shell.Quiet)
    Logger.configure(level: :none)
    Process.group_leader(self(), Process.whereis(:standard_error))

    try do
      fun.()
    after
      Process.group_leader(self(), leader)
      Mix.shell(shell)
      :logger.set_primary_config(:level, level)
    end
  end

  defp checks do
    case compile() do
      :ok -> Doctor.checks(Mix.Project.config()[:app], configure())
      {:error, error} -> Doctor.uncompiled(error)
    end
  end

  # The error of `config/runtime.exs`, or `nil`.
  defp configure do
    Mix.Task.run("app.config")
    nil
  rescue
    error -> error
  end

  # Without writing gizzard.gen.ts, so that the check of it sees what is there.
  defp compile do
    Process.put(:gizzard_no_write, true)

    case Mix.Task.run("compile") do
      {:error, _} -> {:error, "mix compile reports errors"}
      _ -> :ok
    end
  rescue
    error -> {:error, error |> Exception.message() |> String.split("\n") |> hd()}
  catch
    # The compiler ends the task this way when a module does not compile.
    :exit, _ -> {:error, "mix compile reports errors"}
  end

  defp text(checks) do
    failed = Enum.count(checks, &(&1.status == :fail))
    summary = if failed == 0, do: "No problems.", else: "#{failed} #{problems(failed)}."

    Enum.map_join(checks, "\n", &line/1) <> "\n" <> summary
  end

  defp problems(1), do: "problem"
  defp problems(_), do: "problems"

  defp line(%Check{} = check) do
    status = %{ok: "ok  ", fail: "FAIL", skip: "skip"}[check.status]
    read = if check.read, do: " (read from #{check.read})", else: ""

    place =
      if check.status == :fail and check.file,
        do: " at #{check.file}#{number(check.line)}",
        else: ""

    fix = if check.fix, do: "\n      #{check.fix}", else: ""

    "#{status}  #{check.code}  #{check.message}#{read}#{place}#{fix}"
  end

  defp number(nil), do: ""
  defp number(line), do: ":#{line}"

  defp json(checks) do
    JSON.encode!(%{
      ok: Enum.all?(checks, &(&1.status != :fail)),
      checks: Enum.map(checks, &Map.from_struct/1)
    })
  end
end
