defmodule GizzardUITest do
  use ExUnit.Case, async: true

  @layer ~s|@import "@ui-sdk/core/layer.css";|
  @look ~s|@import "@ui-sdk/core/web.css" layer(components);|

  describe "stylesheet/1" do
    test "gets one import before Tailwind and one after it, once" do
      content = """
      /* A comment */

      @import "tailwindcss" source(none);
      @import "phoenix-colocated/my_app/colocated.css";
      @source "../solid";
      """

      assert {:ok, changed} = GizzardUI.stylesheet(content)

      assert changed == """
             /* A comment */

             #{@layer}
             @import "tailwindcss" source(none);
             #{@look}
             @import "phoenix-colocated/my_app/colocated.css";
             @source "../solid";
             """

      assert GizzardUI.stylesheet(changed) == {:ok, changed}
    end

    test "takes nothing in a comment for an import, and moves nothing by it" do
      content = """
      /* café #{@layer} */
      /*
      @import "tailwindcss";
      */
      @import "tailwindcss";
      """

      assert {:ok, changed} = GizzardUI.stylesheet(content)

      assert changed == """
             /* café #{@layer} */
             /*
             @import "tailwindcss";
             */
             #{@layer}
             @import "tailwindcss";
             #{@look}
             """
    end

    test "keeps the line endings of Windows" do
      assert GizzardUI.stylesheet(~s|@import "tailwindcss";\r\nbody {}\r\n|) ==
               {:ok, ~s|#{@layer}\r\n@import "tailwindcss";\r\n#{@look}\r\nbody {}\r\n|}
    end

    test "without Tailwind is left to its owner" do
      assert GizzardUI.stylesheet("body { margin: 0 }\n") == :error
      assert GizzardUI.stylesheet(~s|@import "tailwindcss/preflight";\n|) == :error
    end
  end

  describe "imports/3" do
    test "follow the one of the islands, and only those that are missing" do
      content = """
      defmodule MyAppWeb do
        quote do
          import MyAppWeb.CoreComponents
          import MyAppWeb.Islands
        end
      end
      """

      modules = GizzardUI.modules(["dialog", "select"], "MyAppWeb")
      assert modules == ["MyAppWeb.UI.Dialog", "MyAppWeb.UI.Select"]

      assert {:ok, first} = GizzardUI.imports(content, "MyAppWeb", ["MyAppWeb.UI.Select"])
      assert first =~ "    import MyAppWeb.Islands\n    import MyAppWeb.UI.Select\n  end"

      assert {:ok, second} = GizzardUI.imports(first, "MyAppWeb", modules)
      added = "Islands\n    import MyAppWeb.UI.Dialog\n    import MyAppWeb.UI.Select\n  end"
      assert second =~ added
      assert GizzardUI.imports(second, "MyAppWeb", modules) == {:ok, second}
    end

    test "keep the line endings of Windows" do
      assert GizzardUI.imports("  import A.Islands\r\nend\r\n", "A", ["A.UI.Select"]) ==
               {:ok, "  import A.Islands\r\n  import A.UI.Select\r\nend\r\n"}
    end

    test "are left to the owner where the islands are not imported in one place" do
      line = "import MyAppWeb.Islands\n"
      assert GizzardUI.imports("", "MyAppWeb", ["MyAppWeb.UI.Select"]) == :error
      assert GizzardUI.imports("# " <> line, "MyAppWeb", ["MyAppWeb.UI.Select"]) == :error
      assert GizzardUI.imports(line <> line, "MyAppWeb", ["MyAppWeb.UI.Select"]) == :error
    end
  end

  describe "in an application's directory" do
    @describetag :tmp_dir

    defp write(directory, path, content) do
      path = Path.join(directory, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
    end

    test "the web module is the one that a file defines, whatever its name", %{tmp_dir: directory} do
      assert GizzardUI.web(directory, nil) == {:error, []}
      write(directory, "lib/graphql_web.ex", "defmodule GraphQLWeb do\nend\n")
      assert GizzardUI.web(directory, nil) == {:ok, "GraphQLWeb", "graphql_web"}
      assert GizzardUI.web(directory, "GraphQLWeb") == {:ok, "GraphQLWeb", "graphql_web"}
      assert GizzardUI.web(directory, "GraphqlWeb") == {:error, ["GraphQLWeb"]}

      write(directory, "lib/admin_web.ex", "defmodule AdminWeb do\nend\n")
      assert GizzardUI.web(directory, nil) == {:error, ["AdminWeb", "GraphQLWeb"]}
      assert GizzardUI.web(directory, "AdminWeb") == {:ok, "AdminWeb", "admin_web"}

      write(directory, "lib/shop/site.ex", "defmodule Shop.Site do\nend\n")
      write(directory, "lib/site.ex", "defmodule Site do\nend\n")
      assert GizzardUI.web(directory, "Site") == {:ok, "Site", "site"}
    end

    test "a file is foreign unless it has what the components take from it", %{tmp_dir: directory} do
      files = GizzardUI.files(GizzardUI.components(), "my_app_web")
      assert GizzardUI.foreign(directory, files) == []

      for {template, path} <- files,
          do: write(directory, path, GizzardUI.render(template, "MyAppWeb"))

      assert GizzardUI.foreign(directory, files) == []

      # Changed by its owner, and still the component.
      write(
        directory,
        "assets/solid/ui/Select.tsx",
        "// mine\nexport function OptionSelect() {}\n"
      )

      assert GizzardUI.foreign(directory, files) == []

      write(directory, "assets/solid/ui/Select.tsx", "export function Other() {}\n")

      write(
        directory,
        "lib/my_app_web/components/ui/field.ex",
        "defmodule MyAppWeb.UI.Field do\nend"
      )

      assert Enum.sort(GizzardUI.foreign(directory, files)) == [
               "assets/solid/ui/Select.tsx",
               "lib/my_app_web/components/ui/field.ex"
             ]
    end

    # On a disk that ignores case, as those of macOS and Windows, `Select.tsx` would be this file.
    test "a file or directory of another case is foreign", %{tmp_dir: directory} do
      write(directory, "assets/solid/ui/select.tsx", "export function OptionSelect() {}\n")
      files = [{"solid/ui/Select.tsx", "assets/solid/ui/Select.tsx"}]
      assert GizzardUI.foreign(directory, files) == ["assets/solid/ui/select.tsx"]

      write(directory, "other/UI/button.tsx", "")

      assert GizzardUI.foreign(directory, [{"solid/ui/Select.tsx", "other/ui/Select.tsx"}]) ==
               ["other/UI"]
    end
  end

  test "components share files, which are named once" do
    paths = for {_, path} <- GizzardUI.files(["select", "combobox"], "my_app_web"), do: path
    assert paths == Enum.uniq(paths)
    assert "lib/my_app_web/components/ui/field.ex" in paths
    assert "assets/solid/UiCombobox.tsx" in paths
    refute "assets/solid/UiDialog.tsx" in paths
  end

  test "the documents name this version" do
    requirement =
      ~s|{:gizzard_ui, "~> #{Mix.Project.config()[:version]}", only: :dev, runtime: false}|

    for document <- ["README.md", "../gizzard/guides/ui-sdk.md"],
        do: assert(File.read!(document) =~ requirement, document)
  end
end
