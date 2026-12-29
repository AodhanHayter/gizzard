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
             ~w(async_list boom_effect boom_render card checkout coded_rows contact counter custom_checkout
         dialog feed fetched keyless_rows lazy_note links nav_bar order panel person_card picker probe
         rows server_only slow staff tag_picker todos)a

    assert %{
             module: Gizzard.TestApp.Islands,
             file: "test/support/islands.ex",
             component: "test/support/assets/solid/Counter.tsx",
             solid_dir: "test/support/assets/solid"
           } = Enum.find(islands, &(&1.name == :counter))
  end

  test "GZ503: an application that cannot be loaded" do
    error = assert_raise ArgumentError, fn -> Info.islands(:nope) end

    assert Exception.message(error) ==
             ~s(gizzard GZ503: cannot load the application :nope: {~c"no such file or directory", ~c"nope.app"}. ) <>
               "Pass the name of a compiled application, such as Gizzard.Info.islands(:my_app)."
  end

  test "mix gizzard.list prints each island with its component and props" do
    assert list([]) =~ """
           <.counter>  Gizzard.TestApp.Islands  test/support/islands.ex:31
             test/support/assets/solid/Counter.tsx
             label: :string
             count: :integer
           """
  end

  test "events, replies and pushes are part of a declaration, in text and in JSON" do
    assert %{events: [%{name: :bump, reply: %{count: :integer}}], pushes: [%{name: :bumped}]} =
             Enum.find(Info.islands(:gizzard), &(&1.name == :order))

    assert list([]) =~ """
             count: :integer
             event bump: %{}, reply: %{count: :integer}
             push bumped: %{count: :integer}
           """

    assert %{
             "events" => [
               %{
                 "name" => "bump",
                 "payload" => "%{}",
                 "reply" => "%{count: :integer}",
                 "typescript" => %{"payload" => "Record<string, never>"},
                 "required" => true
               }
             ],
             "pushes" => [%{"name" => "bumped", "payload" => "%{count: :integer}"}]
           } = list(["--json"]) |> JSON.decode!() |> Enum.find(&(&1["name"] == "order"))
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
