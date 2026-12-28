defmodule GizzardUITest do
  use ExUnit.Case, async: true

  test "the stylesheet gets one import before Tailwind and one after it, once" do
    content = """
    /* A comment */

    @import "tailwindcss" source(none);
    @import "phoenix-colocated/my_app/colocated.css";
    @source "../solid";
    """

    assert {:ok, changed} = GizzardUI.stylesheet(content)

    assert changed == """
           /* A comment */

           @import "@ui-sdk/core/layer.css";
           @import "tailwindcss" source(none);
           @import "@ui-sdk/core/web.css" layer(components);
           @import "phoenix-colocated/my_app/colocated.css";
           @source "../solid";
           """

    assert GizzardUI.stylesheet(changed) == {:ok, changed}
  end

  test "a stylesheet without Tailwind is left to its owner" do
    assert GizzardUI.stylesheet("body { margin: 0 }\n") == :error
    assert GizzardUI.stylesheet(~s|@import "tailwindcss/preflight";\n|) == :error
  end

  test "the imports follow the one of the islands, and only those that are missing" do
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

    assert second =~
             "Islands\n    import MyAppWeb.UI.Dialog\n    import MyAppWeb.UI.Select\n  end"

    assert GizzardUI.imports(second, "MyAppWeb", modules) == {:ok, second}
  end

  test "a web module that does not import the islands in one place is left to its owner" do
    line = "import MyAppWeb.Islands\n"
    assert GizzardUI.imports("", "MyAppWeb", ["MyAppWeb.UI.Select"]) == :error
    assert GizzardUI.imports(line <> line, "MyAppWeb", ["MyAppWeb.UI.Select"]) == :error
  end

  test "components share files, which are named once" do
    paths = for {_, path} <- GizzardUI.files(["select", "combobox"], "my_app_web"), do: path
    assert paths == Enum.uniq(paths)
    assert "lib/my_app_web/components/ui/field.ex" in paths
    assert "assets/solid/UiCombobox.tsx" in paths
    refute "assets/solid/UiDialog.tsx" in paths
  end
end
