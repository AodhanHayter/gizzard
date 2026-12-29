defmodule Gizzard.SSR.ReleaseTest do
  # What server rendering may do to the VM that it runs in, which is nothing. Each test starts a VM of its own with
  # `test/support/release.exs`, in a directory under `tmp/`, where a crash dump would land.
  use ExUnit.Case,
    async: true,
    parameterize: [
      %{scenario: "over_budget", what: "renders over the time budget"},
      %{scenario: "pool_crashes", what: "a pool that crashes again and again"},
      %{scenario: "no_bundle", what: "a pool without a bundle"},
      %{scenario: "vm_dies", what: "the end of the VM while Node is in a loop"},
      %{
        scenario: "broken_bundle",
        what: "a bundle that fails at boot",
        code: ~s|throw new Error("broken at boot");|
      },
      %{scenario: "broken_bundle", what: "a bundle that never starts", code: "for (;;) {}"}
    ]

  @moduletag :slow
  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    bin = Path.join(dir, "bin")
    File.mkdir_p!(bin)
    File.ln_s!(System.find_executable("node"), Path.join(bin, "node"))
    # A copy under a path of its own, by which this test's Node processes are told from any other.
    bundle = Path.join(dir, "bundle.mjs")
    File.cp!(Path.expand("../support/ssr_bundle.mjs", __DIR__), bundle)

    on_exit(fn ->
      for {pid, _} <- node_processes(bundle), do: System.cmd("kill", ["-9", pid])
    end)

    %{bin: bin, bundle: bundle}
  end

  defp run(scenario, %{tmp_dir: dir, bin: bin, bundle: bundle}) do
    paths = Path.wildcard(Path.join(Mix.Project.build_path(), "lib/*/ebin"))
    script = Path.expand("../support/release.exs", __DIR__)
    arguments = Enum.flat_map(paths, &["-pa", &1]) ++ [script, scenario, bundle, bin]

    # To a file: a Node process that outlives the VM would keep a pipe open, and this would wait for it.
    log = Path.join(dir, "log")
    command = ["-c", ~s(log="$1"; shift; exec elixir "$@" >"$log" 2>&1), "sh", log | arguments]
    {_, status} = System.cmd("/bin/sh", command, cd: dir)
    {File.read!(log), status}
  end

  # The Node processes that run `bundle`, with their command lines.
  defp node_processes(bundle) do
    {output, 0} = System.cmd("ps", ["-A", "-ww", "-o", "pid=,command="])

    for line <- String.split(output, "\n", trim: true),
        [pid, command] = String.split(line, " ", parts: 2, trim: true),
        command =~ "runner.js" and command =~ bundle,
        do: {pid, command}
  end

  defp assert_no_node(bundle, tries \\ 50) do
    case node_processes(bundle) do
      [] ->
        :ok

      _ when tries > 0 ->
        Process.sleep(20)
        assert_no_node(bundle, tries - 1)

      left ->
        flunk("still running: #{inspect(left)}")
    end
  end

  test "the VM runs on, and no Node process is left", %{scenario: scenario} = context do
    if context[:code], do: File.write!(context.bundle, context.code)
    {output, status} = run(scenario, context)

    assert {String.contains?(output, "up\n"), status} == {true, 0}, output
    refute output =~ "Application gizzard exited"
    assert_no_node(context.bundle)
    logged(context.what, output)
  end

  defp logged("a pool without a bundle", output) do
    assert [_] = Regex.scan(~r/GZ611/, output)

    assert output =~
             "gizzard GZ611: the server renderer Gizzard.SSR.Node did not start, so pages are sent without " <>
               "server rendering:\n\ngizzard GZ607: Gizzard.SSR.Node got no bundle:."

    assert output =~
             "\n\nFix its options in config :gizzard, :ssr. Gizzard tries again after a growing pause, and logs " <>
               "this once."
  end

  defp logged("a bundle that fails at boot", output),
    do: assert([_] = Regex.scan(~r/GZ605/, output))

  defp logged(_what, _output), do: :ok
end
