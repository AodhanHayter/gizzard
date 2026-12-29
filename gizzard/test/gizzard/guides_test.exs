defmodule Gizzard.GuidesTest do
  # The documents' code is what the example application and the tests hold. `mix guides` writes them.
  use ExUnit.Case, async: true

  alias Gizzard.Doctor.Dockerfile
  alias Gizzard.Guides

  test "there are documents to check" do
    documents = Guides.documents()

    for guide <-
          ~w(getting-started declaring-islands events-and-pushes streams slots forms-and-uploads
                    server-rendering ash ui-sdk testing deployment troubleshooting) do
      assert "guides/#{guide}.md" in documents
    end
  end

  for document <- Guides.documents() do
    test "#{document} is as its sources are, and types in no code of its own" do
      content = File.read!(unquote(document))

      assert Guides.render(content) == content,
             "#{unquote(document)} is stale. Run mix guides, and commit it."

      assert Guides.typed_blocks(content) == []
    end
  end

  test "each requirement of gizzard is the one for the version in mix.exs" do
    {paths, 0} =
      System.cmd(
        "git",
        ~w(ls-files ../README.md README.md guides usage-rules.md usage-rules ../examples lib docs)
      )

    # In `deps`, and as `mix igniter.install` and npm take a version.
    spellings = ~r/\{:gizzard,\s*"([^"]*)"|\bgizzard@((?:~>\s*)?\d[\w.+-]*\w)/
    version = Mix.Project.config()[:version]

    found =
      for path <- String.split(paths, "\n", trim: true),
          match <- Regex.scan(spellings, File.read!(path), capture: :all_but_first),
          do: {path, List.last(match)}

    # `~> 0.1` does not take a pre-release, so Hex would find no version.
    expected = "~> #{version}"

    assert {"guides/getting-started.md", expected} in found

    # After `@` the version can stand alone.
    assert Enum.reject(found, fn {_, asked} -> asked in [expected, version] end) == []
  end

  test "no document uses the navigation of the example application, which none defines" do
    assert Enum.filter(Guides.documents(), &(File.read!(&1) =~ ~r/nav_?bar/i)) == []
  end

  test "a missing file or region fails the build" do
    for {source, reason} <- [
          {"../examples/demo/nowhere.ex#cart", ~r/no such file/},
          {"../examples/demo/lib/demo_web/islands.ex#nowhere", "has no region nowhere"}
        ] do
      assert_raise_matching(reason, fn ->
        Guides.render("<!-- code: #{source} -->\n<!-- /code -->\n")
      end)
    end
  end

  defp assert_raise_matching(reason, fun) do
    fun.()
    flunk("nothing was raised")
  rescue
    error in [File.Error, ArgumentError] -> assert Exception.message(error) =~ reason
  end

  test "a region is taken without its markers and without its indentation" do
    rendered =
      Guides.render(
        "<!-- code: ../examples/demo/lib/demo_web/islands.ex#hello -->\n<!-- /code -->\n"
      )

    assert rendered =~
             "```elixir\n@doc \"A greeting with a button. Renders assets/solid/Hello.tsx.\""

    refute rendered =~ "region"
  end

  test "regions of one name are put together" do
    rendered =
      Guides.render(
        "<!-- code: ../examples/demo/lib/demo_web/islands.ex#module -->\n<!-- /code -->\n"
      )

    assert rendered =~ ~r/```elixir\ndefmodule DemoWeb.Islands do\n.*  use Gizzard\n\n  @doc/s
    assert rendered =~ "  solid :hello\nend\n```"
    refute rendered =~ "LineItem"
  end

  @tag :tmp_dir
  test "another name that is there twice, or a region inside itself, fails the build", %{
    tmp_dir: directory
  } do
    once = "# region: a\nx = 1\n# endregion\n"
    path = Path.join(directory, "twice.ex")
    marker = &"<!-- code: #{path}##{&1} -->\n<!-- /code -->\n"

    File.write!(path, once <> once)
    assert_raise_matching("more than one region a", fn -> Guides.render(marker.("a")) end)

    for name <- ["a", "module"] do
      File.write!(path, "# region: #{name}\n# region: #{name}\nx = 1\n# endregion\n# endregion\n")

      assert_raise_matching("region #{name} is inside itself", fn ->
        Guides.render(marker.(name))
      end)
    end
  end

  test "typed code is found" do
    assert Guides.typed_blocks("text\n```elixir\nx = 1\n```\n") == ["```elixir", "```"]
    assert Guides.typed_blocks("text\n~~~elixir\nx = 1\n~~~\n") == ["~~~elixir", "~~~"]

    assert Guides.typed_blocks("- item\n\n  ```js\n  x\n  ```\n> ~~~\n") == [
             "  ```js",
             "  ```",
             "> ~~~"
           ]

    assert Guides.typed_blocks("<pre>x = 1</pre>\n") == ["<pre>x = 1</pre>"]
    # Indented, after an empty line, also under a list.
    assert Guides.typed_blocks("text\n\n    x = 1\n    y = 2\n") == ["    x = 1", "    y = 2"]
    assert Guides.typed_blocks("text\n\n\tx = 1\n") == ["\tx = 1"]
    assert Guides.typed_blocks("- item\n\n      x = 1\n") == ["      x = 1"]
  end

  test "text that is indented and is not code is let through" do
    assert Guides.typed_blocks("a paragraph\n    that goes on\n") == []
    assert Guides.typed_blocks("- item\n  that goes on\n\n  and its second paragraph\n") == []
    assert Guides.typed_blocks("1. item\n\n   - inner\n     that goes on\n") == []
    # Between markers, code is as its source is.
    marked = "<!-- code: a.ex -->\n```elixir\n\n    x = 1\n```\n<!-- /code -->\n"
    assert Guides.typed_blocks(marked) == []
  end

  test "each mix task that the documents run exists" do
    Mix.Task.load_all()

    tasks =
      "../examples/demo/commands.sh"
      |> File.read!()
      |> then(
        &Regex.scan(~r/^\s*(?:[A-Z_]+=\S+ )*mix ([a-z_.0-9]+)/m, &1, capture: :all_but_first)
      )
      |> Enum.map(&hd/1)
      |> Enum.uniq()

    # From Phoenix, the `igniter_new` archive and Mix, and the example application's alias `setup`.
    elsewhere = ~w(archive.install igniter.install phx.gen.secret setup)

    assert [_ | _] = tasks

    for task <- tasks -- elsewhere do
      assert Mix.Task.get(task), "commands.sh runs `mix #{task}`, which no dependency has"
    end
  end

  test "the Dockerfile of the deployment guide passes the doctor's checks" do
    checks = Dockerfile.checks(File.read!("../examples/demo/Dockerfile"), true)

    assert Enum.map(checks, & &1.status) == [:ok, :ok], inspect(checks)
  end

  test "the resources of the Ash guide are as `mix format` writes them in an Ash application" do
    # As `mix igniter.install ash` configures it. Nothing else here uses that formatter.
    Application.put_env(:spark, :formatter,
      remove_parens?: true,
      "Ash.Resource": [section_order: [:resource, :actions, :attributes]],
      "Ash.Domain": [section_order: [:resources]]
    )

    on_exit(fn -> Application.delete_env(:spark, :formatter) end)

    {rules, _} = Code.eval_file(Path.join(Mix.Project.deps_paths()[:ash], ".formatter.exs"))
    source = File.read!("../examples/demo/lib/demo/events.ex")
    assert Spark.Formatter.format(source, [extension: ".ex"] ++ rules[:export]) == source
  end

  test "the compiler's own documentation keeps LiveView's compiler" do
    path = "lib/mix/tasks/compile.gizzard.ex"
    [_, compilers] = Regex.run(~r/\[compilers: (.+), \.\.\.\]/, File.read!(path))

    assert {[:phoenix_live_view | others], []} = Code.eval_string(compilers)
    assert others == Mix.compilers() ++ [:gizzard]
  end
end
