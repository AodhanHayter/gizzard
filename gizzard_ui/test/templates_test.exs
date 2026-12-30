defmodule GizzardUI.TemplatesTest do
  # The templates are the files of `examples/ui_sdk`, whose own tests prove that they work.
  use ExUnit.Case, async: true

  @example Path.expand("../../examples/ui_sdk", __DIR__)

  for {template, path} <- GizzardUI.files(GizzardUI.components(), "ui_kit_web") do
    test "#{template} is the example's" do
      assert File.read!(GizzardUI.template_path(unquote(template))) ==
               File.read!(Path.join(@example, unquote(path))),
             "#{unquote(template)} is stale. Run mix run templates.exs, and commit it."
    end

    test "#{template} is written without marks, and formatted" do
      content = GizzardUI.render(unquote(template), "ShopWeb")
      refute content =~ ~r/UiKit|ui_kit|region/
      refute content =~ "\n\n\n"
      # The application may not have Tailwind.
      refute content =~ "class="

      if Path.extname(unquote(template)) == ".ex" do
        locals = [attr: 2, attr: 3, slot: 2, event: 2, solid: 1]

        assert content ==
                 IO.iodata_to_binary([
                   Code.format_string!(content, locals_without_parens: locals),
                   "\n"
                 ])
      end
    end
  end

  test "the npm packages are the versions of the example" do
    %{"dependencies" => dependencies} =
      JSON.decode!(File.read!(Path.join(@example, "assets/package.json")))

    assert GizzardUI.packages() ==
             for(name <- ~w(@ui-sdk/core @ui-sdk/solid), do: "#{name}@#{dependencies[name]}")
  end
end
