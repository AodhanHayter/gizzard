defmodule Gizzard.InstallApp do
  @moduledoc false
  # A generated Phoenix application, for the tests that install Gizzard into one (`mix test.install`). It is made under
  # the system's temporary directory: inside this repository, Node would find a package that the application lacks in
  # the repository's `node_modules`, and the test would pass where an application fails.

  import ExUnit.Assertions, only: [flunk: 1]

  alias Gizzard.OldestDeps

  @repository Path.expand("../..", __DIR__)
  @archives Path.join(@repository, "tmp/mix_archives")
  @browser Path.join(@repository, "test/install/browser.mjs")

  # What the research and the guides were checked against. A newer generator may write other files.
  @phx_new "1.8.19"
  @igniter_new "0.5.35"

  # Unset in every command, so that this run's own settings do not reach the application. With `CI`, Vite would outlive
  # the Phoenix server that started it.
  @unset ~w(CI MIX_ENV MIX_DEPS_PATH MIX_BUILD_PATH MIX_BUILD_ROOT MIX_LOCKFILE GIZZARD_LIVE_VIEW GIZZARD_DEPS)

  @doc """
  Generates a new application and returns its directory. It is always the same one, because Mix compiles a package again
  where its path is another. The packages are fetched and compiled once, with Igniter, which each
  `mix igniter.install` adds and takes away. Mix still decides which of them fit. Gizzard itself is always compiled.
  """
  def new!(arguments \\ []) do
    archives!()

    parent =
      Path.join([System.tmp_dir!(), "gizzard_install", Path.basename(Gizzard.MixProject.tmp())])

    File.mkdir_p!(parent)
    # macOS links the temporary directory, and Vite compares real paths.
    {parent, 0} = System.cmd("pwd", ["-P"], cd: parent)
    app = Path.join(String.trim(parent), "my_app")
    root = if "--umbrella" in arguments, do: app <> "_umbrella", else: app
    packages = root <> "_packages"

    if File.dir?(packages) do
      # Those of `prod` and `test` too, once an application has compiled them.
      copy_packages!(root, packages)
      generate!(root, arguments)
    else
      generate!(root, arguments)
      web = if root == app, do: app, else: Path.join(root, "apps/my_app_web")
      igniter = ~s|{:igniter, "~> 0.6"},\n      {:phoenix, "|
      replace!(web, "mix.exs", ~s|{:phoenix, "|, igniter)
      mix!(root, ["deps.get"])
      mix!(root, ["deps.compile"])
      copy_packages!(root, packages)
      generate!(root, arguments)
    end

    copy_packages!(packages, root)
    if OldestDeps.on?(), do: OldestDeps.lock!(app)
    app
  end

  defp generate!(root, arguments) do
    File.rm_rf!(root)
    phx_new = ["phx.new", "my_app", "--no-version-check", "--no-install"]
    mix!(Path.dirname(root), phx_new ++ arguments)
  end

  defp copy_packages!(from, to) do
    # A copy costs next to nothing where the disk can share. With their times, by which Mix tells what is compiled.
    {cp, share} =
      if match?({:unix, :darwin}, :os.type()),
        do: {"/bin/cp", "-c"},
        else: {"cp", "--reflink=auto"}

    for pattern <- ["deps/*", "_build/*/lib/*"],
        path <- Path.wildcard(Path.join(from, pattern)),
        Path.basename(path) not in ~w(gizzard my_app my_app_web),
        File.lstat!(path).type == :directory,
        target = Path.join(to, Path.relative_to(path, from)),
        not File.exists?(target) do
      File.mkdir_p!(Path.dirname(target))
      {_, 0} = System.cmd(cp, ["-Rp", share, path, target], stderr_to_stdout: true)
    end
  end

  defp archives! do
    unless File.exists?(Path.join(@archives, "phx_new-#{@phx_new}")) do
      File.mkdir_p!(@archives)
      mix!(@archives, ["local.hex", "--force", "--if-missing"])
      mix!(@archives, ["archive.install", "hex", "phx_new", @phx_new, "--force"])
    end

    unless File.exists?(Path.join(@archives, "igniter_new-#{@igniter_new}")) do
      mix!(@archives, ["archive.install", "hex", "igniter_new", @igniter_new, "--force"])
    end
  end

  @doc """
  Puts Gizzard's package in `deps/gizzard`, where a Hex dependency is: without the repository around it. The
  application names it with `path: "deps/gizzard"`. `npm run build` must have written `priv/static/`.
  """
  def vendor!(app) do
    package = Path.join(app, "deps/gizzard")
    File.mkdir_p!(Path.join(package, "priv"))

    for path <- ["lib", "priv/static", "mix.exs", "package.json", ".formatter.exs"] do
      File.cp_r!(Path.join(@repository, path), Path.join(package, path))
    end
  end

  @doc "Runs `mix` in `directory`. Fails with the output if it does, and returns the output."
  def mix!(directory, arguments, env \\ []), do: cmd!("mix", arguments, directory, env)

  @doc "Runs a program in `directory`. Fails with the output if it does, and returns the output."
  def cmd!(program, arguments, directory, env \\ []) do
    case run(directory, program, arguments, env) do
      {output, 0} ->
        output

      {output, status} ->
        flunk("#{program} #{Enum.join(arguments, " ")} exited with #{status}:\n#{output}")
    end
  end

  @doc "Runs `mix` in `directory` and returns its standard output alone, as a program reads it, and its status."
  def stdout(directory, arguments, env \\ []),
    do: System.cmd("mix", arguments, cd: directory, env: env(env))

  @doc "Runs a program in `directory` and returns its output and exit status."
  def run(directory, program, arguments, env \\ []) do
    {output, status} =
      System.cmd(program, arguments, cd: directory, env: env(env), stderr_to_stdout: true)

    {readable(output), status}
  end

  # Without colours, and only the last of the lines that a spinner writes over one another.
  defp readable(output) do
    output
    |> String.replace(~r/\e\[[0-9;]*[A-Za-z]/, "")
    |> String.split("\n")
    |> Enum.map_join(
      "\n",
      &(&1 |> String.trim_trailing("\r") |> String.split("\r") |> List.last())
    )
  end

  defp env(env) do
    Map.to_list(
      Map.merge(
        Map.new(@unset, &{&1, nil}),
        Map.new([{"MIX_ARCHIVES", @archives} | env])
      )
    )
  end

  def read!(app, path), do: File.read!(Path.join(app, path))

  def write!(app, path, content) do
    path = Path.join(app, path)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, content)
  end

  @doc "Replaces `anchor`, which the file must hold exactly once."
  def replace!(app, path, anchor, replacement) do
    content = read!(app, path)

    case String.split(content, anchor) do
      [before, rest] -> write!(app, path, before <> replacement <> rest)
      parts -> flunk("#{path} holds #{inspect(anchor)} #{length(parts) - 1} times:\n#{content}")
    end
  end

  @doc "Every file of the application that its owner would commit, with its content."
  def snapshot(app) do
    ignored = ["_build", "deps", "node_modules", "priv/static", "priv/ssr", ".git"]

    for path <- Path.wildcard(Path.join(app, "**"), match_dot: true),
        File.regular?(path),
        relative = Path.relative_to(path, app),
        not Enum.any?(ignored, &String.contains?("/#{relative}/", "/#{&1}/")),
        into: %{},
        do: {relative, File.read!(path)}
  end

  @doc """
  Starts a server and waits until each of `ports` answers. Returns what `stop!/1` takes. It is also stopped when the
  test ends, however it ends.
  """
  def serve!(program, arguments, directory, ports, env \\ []) do
    Enum.each(ports, &free!/1)

    server =
      Port.open({:spawn_executable, program}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        args: arguments,
        cd: directory,
        env: Enum.map(env(env), &port_env/1)
      ])

    {:os_pid, os_pid} = Port.info(server, :os_pid)

    ExUnit.Callbacks.on_exit(fn ->
      System.cmd("kill", [to_string(os_pid)], stderr_to_stdout: true)
    end)

    listening!(server, ports, 600)
    %{port: server, os_pid: os_pid, ports: ports}
  end

  defp port_env({name, nil}), do: {String.to_charlist(name), false}
  defp port_env({name, value}), do: {String.to_charlist(name), String.to_charlist(value)}

  def stop!(%{port: server, os_pid: os_pid, ports: ports}) do
    System.cmd("kill", [to_string(os_pid)])

    receive do
      {^server, {:exit_status, _}} -> :ok
    after
      30_000 -> flunk("the server did not stop")
    end

    Enum.each(ports, &free!(&1, 100))
    output(server)
  end

  @doc "What a server has printed so far."
  def output(%{port: server}), do: output(server)

  def output(server) do
    server
    |> drain()
    |> String.split("\n")
    # There is no database, which no test here needs. The repository says so without end.
    |> Enum.reject(&(&1 =~ "Postgrex.Protocol"))
    |> Enum.join("\n")
  end

  defp drain(server) do
    receive do
      {^server, {:data, data}} -> data <> drain(server)
    after
      0 -> ""
    end
  end

  # Vite listens on whichever address `localhost` is first, which on macOS is `::1` alone.
  defp open?(port) do
    Enum.any?([{{127, 0, 0, 1}, []}, {{0, 0, 0, 0, 0, 0, 0, 1}, [:inet6]}], fn {address, options} ->
      case :gen_tcp.connect(address, port, options, 200) do
        {:ok, socket} ->
          :gen_tcp.close(socket)
          true

        {:error, _} ->
          false
      end
    end)
  end

  defp free!(port, tries \\ 0) do
    cond do
      not open?(port) ->
        :ok

      tries == 0 ->
        flunk("port #{port} is in use. `mix test.install` needs ports 4000, 4750, 5173 and 5200.")

      true ->
        Process.sleep(100)
        free!(port, tries - 1)
    end
  end

  defp listening!(_server, [], _tries), do: :ok

  defp listening!(server, [port | rest] = ports, tries) do
    if open?(port) do
      listening!(server, rest, tries)
    else
      receive do
        {^server, {:exit_status, status}} ->
          flunk("the server exited with #{status}:\n#{output(server)}")
      after
        100 ->
          if tries == 0, do: flunk("nothing listens on #{port}:\n#{output(server)}")
          listening!(server, ports, tries - 1)
      end
    end
  end

  @doc "Opens `url` in Chromium with `test/install/browser.mjs`. `spec` is described there."
  def browser!(url, spec), do: cmd!("node", [@browser, url, JSON.encode!(spec)], @repository)

  @doc """
  Starts the development server, opens `path` in a browser, stops the server and returns what it printed. `vite` is
  the port of the application's Vite server.
  """
  def dev!(app, path, spec, vite \\ 5173) do
    if OldestDeps.on?(), do: OldestDeps.assert_locked(app)
    server = serve!(System.find_executable("mix"), ["phx.server"], app, [4000, vite])
    browser!("http://localhost:4000#{path}", spec)
    stop!(server)
  end

  @doc """
  Builds a release as a Dockerfile would, in that order, starts it on port 4750 and opens `path` in a browser. Returns
  what the release printed. `web` is the application that has the assets, where that is one of an umbrella.
  """
  def release!(app, path, spec, web \\ nil) do
    build = [{"MIX_ENV", "prod"}]
    mix!(app, ["deps.get", "--only", "prod"], build)
    mix!(app, ["compile", "--warnings-as-errors"], build)

    # Not `mix assets.deploy`: it runs `config/runtime.exs`, which `phoenix_vite` makes read the manifest that this
    # builds. A Dockerfile has not copied that file yet.
    cmd!("npm", ["exec", "--", "vite", "build"], Path.join(web || app, "assets"), [
      {"MIX_BUILD_PATH", Path.join(app, "_build/prod")}
    ])

    mix!(app, ["release", "--overwrite"], build)

    env = [
      {"PHX_SERVER", "true"},
      {"PHX_HOST", "localhost"},
      {"PORT", "4750"},
      {"DATABASE_URL", "ecto://postgres:postgres@localhost/my_app"},
      {"SECRET_KEY_BASE", String.duplicate("s", 64)},
      {"RELEASE_DISTRIBUTION", "none"}
    ]

    bin = Path.join(app, "_build/prod/rel/my_app/bin/my_app")
    server = serve!(bin, ["start"], app, [4750], env)
    # The pages name the origin that a TLS proxy would serve.
    browser!("http://localhost:4750#{path}", Map.put(spec, :proxy, "https://localhost"))
    stop!(server)
  end

  @doc "Type-checks the application's assets."
  def tsc!(app), do: cmd!("npm", ["exec", "--", "tsc", "-p", "."], Path.join(app, "assets"))
end
