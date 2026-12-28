# Copies the templates from `examples/ui_sdk`, where they are compiled, type-checked and driven in a browser. Run
# `mix run templates.exs` after a change there. `test/templates_test.exs` fails if a copy is stale.
for {template, path} <- GizzardUI.files(GizzardUI.components(), "ui_kit_web") do
  target = Path.join("priv/templates", template)
  File.mkdir_p!(Path.dirname(target))
  File.cp!(Path.join("../examples/ui_sdk", path), target)
  IO.puts("copied #{path}")
end
