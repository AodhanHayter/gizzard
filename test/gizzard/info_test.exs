defmodule Gizzard.InfoTest do
  use ExUnit.Case, async: false

  alias Gizzard.Info

  # What the task prints, without Mix's own messages.
  defp list(args) do
    shell = Mix.shell()
    Mix.shell(Mix.Shell.Process)

    try do
      Mix.Task.rerun("gizzard.list", args)
      assert_received {:mix_shell, :info, [output]}
      output
    after
      Mix.shell(shell)
    end
  end

  test "islands/1 returns every declaration of an application, with where it is" do
    islands = Info.islands(:gizzard)

    assert Enum.map(islands, & &1.name) ==
             ~w(boom_effect boom_render coded_rows counter probe rows slow)a

    assert %{
             module: Gizzard.TestApp.Islands,
             file: "test/support/islands.ex",
             component: "test/support/assets/solid/Counter.tsx",
             solid_dir: "test/support/assets/solid"
           } = Enum.find(islands, &(&1.name == :counter))
  end

  test "mix gizzard.list prints each island with its component and props" do
    assert list([]) =~ """
           <.counter>  Gizzard.TestApp.Islands  test/support/islands.ex:31
             test/support/assets/solid/Counter.tsx
             label: :string
             count: :integer
           """
  end

  test "mix gizzard.list --json prints the same as data" do
    islands = list(["--json"]) |> JSON.decode!()

    assert %{
             "name" => "coded_rows",
             "module" => "Gizzard.TestApp.Islands",
             "file" => "test/support/islands.ex",
             "line" => 27,
             "component" => "test/support/assets/solid/Rows.tsx",
             "ssr" => true,
             "schema" => schema,
             "doc" => nil,
             "props" => [
               %{
                 "name" => "items",
                 "type" => "{:list, %{code: :string, name: :string, qty: :integer}}",
                 "typescript" => typescript,
                 "key" => "code",
                 "line" => 26,
                 "doc" => nil
               }
             ]
           } = Enum.find(islands, &(&1["name"] == "coded_rows"))

    assert schema =~ ~r/\A[0-9A-F]+\z/
    assert typescript =~ "readonly code: string;"
  end
end
