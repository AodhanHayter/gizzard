defmodule Gizzard.MixProjectTest do
  # The Mix compiler and `mix gizzard.types` in a project of its own, under tmp/fixture_app, that depends on
  # this repository by path and has neither Ash nor Ecto. Its build is kept between runs, so only the first
  # one is slow.
  use ExUnit.Case, async: false

  @moduletag timeout: 600_000

  @root File.cwd!()
  # A run with dependencies of its own (see mix.exs) keeps its projects apart too.
  @tmp Path.join(@root, Gizzard.MixProject.tmp())
  @deps_path Mix.Project.deps_path()
  @lockfile Path.join(@root, Mix.Project.config()[:lockfile])
  @fixture Path.join(@tmp, "fixture_app")
  @generated Path.join(@fixture, "assets/solid/gizzard.gen.ts")

  @mix_exs """
  defmodule Fixture.MixProject do
    use Mix.Project

    def project do
      [
        app: :fixture_app,
        version: "0.1.0",
        elixir: "~> 1.20",
        elixirc_paths: elixirc_paths(Mix.env()),
        compilers: compilers(System.get_env("GIZZARD_FIRST")),
        deps_path: #{inspect(@deps_path)},
        # `lazy_html` as `mix phx.new` asks for it: the tests read pages with it.
      deps: [{:gizzard, path: #{inspect(@root)}}, {:decimal, ">= 0.0.0"}, {:lazy_html, "~> 0.1"}]
      ]
    end

    def application, do: [extra_applications: [:logger]]

    # As the README says to write it.
    defp compilers(nil), do: [:phoenix_live_view] ++ Mix.compilers() ++ [:gizzard]
    defp compilers(_), do: [:gizzard] ++ Mix.compilers()

    defp elixirc_paths(:test), do: ["lib", "test/support"]
    defp elixirc_paths(_), do: ["lib"]
  end
  """

  # An umbrella whose only application is the project above. It shares the build, so it adds no time.
  @umbrella Path.join(@tmp, "fixture_umbrella")
  @umbrella_exs """
  defmodule FixtureUmbrella.MixProject do
    use Mix.Project

    def project do
      [
        apps_path: "..",
        apps: [:fixture_app],
        lockfile: "../fixture_app/mix.lock",
        deps_path: #{inspect(@deps_path)},
        build_path: "../fixture_app/_build",
        deps: []
      ]
    end
  end
  """

  @item """
  defmodule Fixture.Item do
    defstruct [:name, :secret]
  end
  """

  @islands """
  defmodule Fixture.Islands do
    use Gizzard

    attr :items, {:list, {Fixture.Item, [:name]}}, required: true
    solid :cart
  end
  """

  # The same island after its declaration gained a prop.
  @changed String.replace(@islands, "  solid :cart", "  attr :count, :integer\n  solid :cart")

  setup_all do
    files = %{
      "mix.exs" => @mix_exs,
      "../fixture_umbrella/mix.exs" => @umbrella_exs,
      "mix.lock" => File.read!(@lockfile),
      "config/config.exs" => "import Config\nconfig :phoenix, :json_library, JSON\n",
      "assets/solid/Cart.tsx" => "",
      "test/test_helper.exs" => "ExUnit.start()\n",
      "test/support/compile.ex" => File.read!(Path.join(@root, "test/support/compile.ex")),
      "test/wire_test.exs" => File.read!(Path.join(@root, "test/gizzard/wire_test.exs")),
      "test/solid_test.exs" => File.read!(Path.join(@root, "test/gizzard/solid_test.exs"))
    }

    for {path, content} <- files, do: write(path, content)
    :ok
  end

  setup do
    write("lib/item.ex", @item)
    write("lib/islands.ex", @islands)
    File.rm(@generated)
    :ok
  end

  # Only a changed file gets a new mtime, so that Mix recompiles what changed and nothing else.
  defp write(path, content) do
    path = Path.join(@fixture, path)
    File.mkdir_p!(Path.dirname(path))
    if File.read(path) != {:ok, content}, do: File.write!(path, content)
  end

  defp mix(args, env \\ "dev", extra \\ [], directory \\ @fixture) do
    System.cmd("mix", args,
      cd: directory,
      env: [{"MIX_ENV", env}, {"MIX_BUILD_PATH", nil}, {"MIX_BUILD_ROOT", nil}] ++ extra,
      stderr_to_stdout: true
    )
  end

  defp mix!(args, env \\ "dev", extra \\ []) do
    {output, status} = mix(args, env, extra)
    assert status == 0, output
    output
  end

  test "in dev the compiler writes the file, and only when it changes" do
    mix!(["compile", "--warnings-as-errors"])
    assert File.read!(@generated) =~ "readonly name: unknown;"

    past = {{2020, 1, 1}, {0, 0, 0}}
    File.touch!(@generated, past)
    mix!(["compile", "--force"])
    assert File.stat!(@generated).mtime == past

    write("lib/islands.ex", @changed)
    mix!(["compile"])
    assert File.read!(@generated) =~ "readonly count: number | null;"
    assert mix!(["gizzard.types", "--check"]) =~ "up to date"
  end

  test "listed before the other compilers, as LiveView's is, it runs after them" do
    first = [{"GIZZARD_FIRST", "1"}]
    mix!(["compile"], "dev", first)
    refute File.read!(@generated) =~ "count"

    write("lib/islands.ex", @changed)
    mix!(["compile"], "dev", first)
    assert File.read!(@generated) =~ "count"
  end

  test "outside dev a stale file is left and warned about, which --warnings-as-errors fails" do
    mix!(["compile"])
    before = File.read!(@generated)
    write("lib/islands.ex", @changed)

    warning =
      "warning: gizzard GZ201: assets/solid/gizzard.gen.ts is stale. Run mix gizzard.types and commit it."

    assert mix!(["compile"], "test") =~ warning

    {output, status} = mix(["compile", "--warnings-as-errors"], "test")
    assert status != 0
    assert output =~ warning
    assert File.read!(@generated) == before
  end

  test "without the assets directory, as in a Docker build that copies it later, GZ201 says so" do
    File.rename!(Path.join(@fixture, "assets"), Path.join(@fixture, "assets_later"))

    on_exit(fn ->
      File.rename!(Path.join(@fixture, "assets_later"), Path.join(@fixture, "assets"))
    end)

    assert mix!(["compile"], "test") =~
             "warning: gizzard GZ201: assets/solid/gizzard.gen.ts does not exist. Run mix gizzard.types and " <>
               "commit it. A Dockerfile must copy assets/ before it runs mix compile."
  end

  test "an island under test/ needs an assets/solid/ of its own, and GZ201 says so" do
    source = Path.join(@fixture, "test/support/fakes.ex")
    component = Path.join(@fixture, "assets/solid/Fake.tsx")
    own = Path.join(@fixture, "test/support/assets")

    on_exit(fn -> Enum.each([source, component, own], &File.rm_rf!/1) end)
    write("assets/solid/Fake.tsx", "")

    write(
      "test/support/fakes.ex",
      "defmodule Fixture.Fakes do\n  use Gizzard\n  solid :fake\nend\n"
    )

    # The development build removes what the test build wrote, so no committed file fits both.
    mix!(["gizzard.types"], "test")
    mix!(["compile"])
    {output, status} = mix(["compile", "--warnings-as-errors"], "test")

    assert status != 0

    assert output =~
             "gizzard GZ201: assets/solid/gizzard.gen.ts is stale. <.fake> is declared in " <>
               "test/support/fakes.ex, which only the test environment compiles, so no one file fits every " <>
               "environment. Move its component to test/support/assets/solid/ and run " <>
               "MIX_ENV=test mix gizzard.types."

    File.mkdir_p!(Path.join(own, "solid"))
    File.rename!(component, Path.join(own, "solid/Fake.tsx"))
    assert mix!(["gizzard.types"], "test") =~ "Wrote test/support/assets/solid/gizzard.gen.ts"

    mix!(["compile", "--warnings-as-errors"])
    mix!(["compile", "--warnings-as-errors"], "test")
  end

  test "mix gizzard.types --check fails with the difference, and mix gizzard.types writes it" do
    mix!(["compile"])
    before = File.read!(@generated)
    write("lib/islands.ex", @changed)

    # Also in dev, where compiling alone would have rewritten the file and hidden the difference.
    for env <- ["dev", "test"] do
      {output, status} = mix(["gizzard.types", "--check"], env)

      assert status != 0

      assert output =~
               "** (Mix) gizzard GZ201: assets/solid/gizzard.gen.ts is stale. Run mix gizzard.types and commit it."

      assert output =~ "+  readonly count: number | null;"
      assert File.read!(@generated) == before
    end

    assert mix!(["gizzard.types"], "test") =~ "Wrote assets/solid/gizzard.gen.ts"
    assert mix!(["gizzard.types", "--check"], "test") =~ "up to date"
  end

  test "at the root of an umbrella, mix gizzard.types writes the file of each application" do
    {output, status} = mix(["gizzard.types"], "dev", [], @umbrella)

    assert status == 0, output
    assert output =~ "Wrote assets/solid/gizzard.gen.ts"
    assert File.read!(@generated) =~ "readonly name: unknown;"

    {output, status} = mix(["gizzard.types", "--check"], "dev", [], @umbrella)
    assert {status, output =~ "up to date"} == {0, true}, output
  end

  # Mix runs a compiler that is not recursive in the root, which has no modules. Listed first, it waits for Elixir's.
  for {place, extra} <- [last: [], first: [{"GIZZARD_FIRST", "1"}]] do
    test "at the root of an umbrella, the compiler that is listed #{place} keeps the file" do
      extra = unquote(extra)
      {output, status} = mix(["compile", "--warnings-as-errors"], "dev", extra, @umbrella)
      assert status == 0, output
      assert File.read!(@generated) =~ "readonly name: unknown;"

      write("lib/islands.ex", @changed)
      {output, status} = mix(["compile"], "dev", extra, @umbrella)
      assert status == 0, output
      assert File.read!(@generated) =~ "readonly count: number | null;"

      write("lib/islands.ex", @islands)
      {output, status} = mix(["compile", "--warnings-as-errors"], "test", extra, @umbrella)
      assert status != 0
      assert output =~ "GZ201"
      assert File.read!(@generated) =~ "readonly count: number | null;"
    end
  end

  test "a change to a struct that a declaration names recompiles the declaration" do
    mix!(["compile"])
    write("lib/item.ex", String.replace(@item, ":name", ":title"))

    {output, status} = mix(["compile"])

    assert status != 0
    assert output =~ "gizzard GZ104: attr :items: Fixture.Item has no field :name."
  end

  # What `mix gizzard.doctor` says of this project by code. The npm packages are not installed, so it always fails.
  defp doctor(extra \\ []) do
    {output, 1} =
      System.cmd("mix", ["gizzard.doctor", "--format", "json"],
        cd: @fixture,
        env: [{"MIX_ENV", "dev"}, {"MIX_BUILD_PATH", nil}, {"MIX_BUILD_ROOT", nil}] ++ extra
      )

    %{"checks" => checks} =
      output |> String.trim() |> String.split("\n") |> List.last() |> JSON.decode!()

    Map.new(checks, &{&1["code"], &1})
  end

  test "the doctor tells a config/runtime.exs that raises from code that does not compile" do
    mix!(["gizzard.types"])
    runtime = Path.join(@fixture, "config/runtime.exs")
    on_exit(fn -> File.rm(runtime) end)

    write(
      "config/runtime.exs",
      ~s|import Config\nSystem.get_env("NO_SUCH_URL") \|\| raise "environment variable NO_SUCH_URL is missing"\n|
    )

    checks = doctor()
    refute checks["GZ823"]
    assert %{"status" => "skip", "message" => message, "fix" => fix} = checks["GZ825"]
    assert message =~ "environment variable NO_SUCH_URL is missing"
    refute fix =~ "mix compile"
    # The declarations are compiled, so they are checked.
    assert checks["GZ201"]["status"] == "ok"

    refute doctor([{"NO_SUCH_URL", "x"}])["GZ825"]

    write("config/runtime.exs", "import Config\nconfig :a, [\n")
    assert doctor()["GZ825"]["status"] == "fail"

    File.rm!(runtime)
    write("lib/islands.ex", "defmodule Fixture.Islands do\n")
    checks = doctor()
    assert checks["GZ823"]["status"] == "fail"
    refute checks["GZ825"]
  end

  test "the doctor passes :gizzard listed before :elixir, where it also works" do
    assert doctor([{"GIZZARD_FIRST", "1"}])["GZ812"]["status"] == "ok"
  end

  test "a generated island whose types cannot be written says that the files are there" do
    helpers = Path.join(@fixture, "lib/helpers.ex")
    component = Path.join(@fixture, "assets/solid/Badge.tsx")
    on_exit(fn -> Enum.each([helpers, component], &File.rm/1) end)

    # The task cannot know of this import, and the compiler refuses a function of the same name.
    write("lib/helpers.ex", "defmodule Fixture.Helpers do\n  def badge(value), do: value\nend\n")

    write(
      "lib/islands.ex",
      String.replace(
        @islands,
        "use Gizzard\n",
        "use Gizzard\n  import Fixture.Helpers\n  def shown(value), do: badge(value)\n"
      )
    )

    {output, status} = mix(["gizzard.gen.island", "badge", "label:string"])

    assert status != 0
    assert output =~ "** (Mix) gizzard GZ904: `mix gizzard.types` failed"

    assert output =~
             "<.badge> was declared in lib/islands.ex and assets/solid/Badge.tsx was written"

    refute output =~ "MatchError"
    assert File.read!(component) =~ "BadgeProps"
  end

  test "a refused name writes nothing" do
    {output, status} = mix(["gizzard.gen.island", "node", "label:string"])
    assert status != 0
    assert output =~ "gizzard GZ901: the island \"node\" has the name of something in Elixir"
    assert output =~ "such as node_card. Nothing was written."
    refute File.exists?(Path.join(@fixture, "assets/solid/Node.tsx"))
  end

  test "Gizzard compiles without its optional dependencies, without a warning" do
    {output, status} =
      System.cmd(
        "mix",
        ["compile", "--no-optional-deps", "--warnings-as-errors", "--force"],
        env: [
          {"MIX_ENV", "prod"},
          {"MIX_BUILD_PATH", nil},
          {"MIX_BUILD_ROOT", Path.join(@tmp, "no_optional_deps")}
        ],
        stderr_to_stdout: true
      )

    assert status == 0, output
  end

  test "the core's tests pass in a project with neither Ash nor Ecto" do
    mix!(["compile"])

    assert mix!([
             "run",
             "-e",
             "IO.inspect({Code.ensure_loaded?(Ash), Code.ensure_loaded?(Ecto)})"
           ]) =~ "{false, false}"

    assert mix!(["test"], "test") =~ ~r/\d+ passed/
  end
end
