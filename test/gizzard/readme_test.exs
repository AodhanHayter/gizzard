defmodule Gizzard.ReadmeTest do
  # The island of the README's example compiles, renders and type-checks as it is written there.
  use ExUnit.Case, async: false

  import Gizzard.Test
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias Gizzard.TestApp.Compile
  alias Gizzard.TypeScript

  @endpoint Gizzard.TestApp.Endpoint
  @moduletag timeout: 120_000
  @external_resource "README.md"
  @blocks Regex.scan(~r/^```(\w+)\n(.*?)^```$/ms, File.read!("README.md"),
            capture: :all_but_first
          )

  defp block(language, start) do
    [source] =
      for [^language, source] <- @blocks, String.starts_with?(source, start), do: source

    source
  end

  # The source of one README module, under the namespace of this compilation. A block may hold several.
  defp module(name) do
    [part] =
      for ["elixir", source] <- @blocks,
          part <- String.split(source, ~r/^(?=defmodule )/m),
          String.starts_with?(part, "defmodule MyAppWeb.#{name} do"),
          do: part

    String.replace(part, "MyAppWeb", "NS")
  end

  test "the example compiles, renders and type-checks" do
    islands = String.replace(block("elixir", "defmodule MyAppWeb.Islands"), "MyAppWeb", "NS")
    page = String.replace(block("elixir", "defmodule MyAppWeb.TallyLive"), "MyAppWeb", "NS")
    component = block("tsx", "// assets/solid/Tally.tsx")

    # `load!` fails on any warning, so the example is clean as well as valid.
    namespace =
      Compile.load!([
        {"assets/solid/Tally.tsx", component},
        {"lib/islands.ex", islands},
        {"lib/tally_live.ex", page}
      ])

    live = Module.concat(namespace, TallyLive)

    assert render_component(&live.render/1, count: 3) =~ ~s(data-p-count="3")

    [{_path, generated}] = TypeScript.files(Module.concat(namespace, Islands).__gizzard__())

    assert {"", 0} =
             Compile.type_check([{"gizzard.gen.ts", generated}, {"Tally.tsx", component}])
  end

  # The events, stream and slot examples: each compiles without a warning, renders and type-checks, and the
  # optimistic list is the component that the browser suite drives.
  for {islands, page, component, file, assigns, attribute} <- [
        {"TodoIslands", "TodoLive", "Todos", "Todos.tsx", [todos: []], ~s(data-e-add="add_todo")},
        {"StepperIslands", "StepperLive", "Stepper", "Stepper.tsx", [qty: 1],
         ~s(data-e-set_qty="set_qty")},
        {"FeedIslands", "FeedLive", "Feed", "Feed.tsx", [streams: %{activity: []}],
         ~s(phx-update="stream")},
        {"FoldIslands", "FoldLive", "Fold", "Fold.tsx", [count: 3], ~s(data-phx-portal=")}
      ] do
    test "the #{component} example compiles, renders and type-checks" do
      islands = unquote(islands)
      component = block("tsx", "// assets/solid/#{unquote(file)}")

      namespace =
        Compile.load!([
          {"assets/solid/#{unquote(file)}", component},
          {"lib/islands.ex", module(islands)},
          {"lib/page.ex", module(unquote(page))}
        ])

      live = Module.concat(namespace, unquote(page))

      assert render_component(&live.render/1, unquote(Macro.escape(assigns))) =~
               unquote(attribute)

      [{_path, generated}] =
        TypeScript.files(Module.concat(namespace, islands).__gizzard__())

      assert {"", 0} =
               Compile.type_check([
                 {"gizzard.gen.ts", generated},
                 {unquote(file), component}
               ])
    end
  end

  # The form examples: the same island takes the Ecto changeset's form and the AshPhoenix one. Each LiveView
  # mounts, validates, refuses and saves as written.
  test "the form examples compile, run and type-check" do
    component = block("tsx", "// assets/solid/Signup.tsx")

    elixir = fn start ->
      block("elixir", start) |> String.replace("MyAppWeb", "NS") |> String.replace("MyApp", "NS")
    end

    namespace =
      Compile.load!([
        {"assets/solid/Signup.tsx", component},
        {"lib/islands.ex", elixir.("defmodule MyAppWeb.SignupIslands")},
        {"lib/signup.ex", elixir.("defmodule MyApp.Signup do")},
        {"lib/rsvp.ex", elixir.("defmodule MyApp.Events do")}
      ])

    islands = Module.concat(namespace, SignupIslands)
    [{_path, generated}] = TypeScript.files(islands.__gizzard__())

    assert {"", 0} =
             Compile.type_check([{"gizzard.gen.ts", generated}, {"Signup.tsx", component}])

    for {live, as} <- [{SignupLive, "signup"}, {RsvpLive, "rsvp"}] do
      {:ok, view, _html} = live_isolated(build_conn(), Module.concat(namespace, live))

      render_change(view, "validate", %{
        as => %{"email" => "", "password" => "hunter2", "guests" => %{"0" => %{"name" => "Ann"}}}
      })

      %{"form" => form} = props(island(view, "signup"))
      assert [_ | _] = form["fields"]["email"]["errors"]
      assert form["fields"]["password"]["value"] == ""
      assert [%{"fields" => %{"name" => %{"value" => "Ann"}}}] = form["lists"]["guests"]["rows"]

      render_submit(view, "save", %{as => %{"email" => "a@b.c"}})
      assert render(view) =~ "Saved a@b.c"
    end
  end

  test "the optimistic list is the one that the browser suite drives" do
    assert block("tsx", "// assets/solid/Todos.tsx") ==
             File.read!("test/support/assets/solid/Todos.tsx")
  end

  test "the server rendering setup names adapters and options that the library takes" do
    text = File.read!("README.md")

    adapters =
      for [value] <-
            Regex.scan(~r/^config :gizzard, :ssr, (\{.+\})$/m, text, capture: :all_but_first) do
        {{adapter, opts}, []} = Code.eval_string(value)

        behaviours =
          adapter.module_info(:attributes) |> Keyword.get_values(:behaviour) |> Enum.concat()

        assert Gizzard.SSR.Adapter in behaviours
        {adapter, Keyword.keys(opts)}
      end

    assert adapters == [{Gizzard.SSR.Vite, [:url]}, {Gizzard.SSR.Node, [:bundle]}]

    plugs = Regex.scan(~r/^\s*plug Gizzard\.SSR(?:, (.+))?$/m, text)
    assert [_, _] = plugs

    for plug <- plugs do
      {opts, []} = Code.eval_string("[#{Enum.at(plug, 1)}]")
      Gizzard.SSR.init(opts)
    end
  end

  test "the setup keeps LiveView's compiler, in the README and in the compiler's own documentation" do
    for path <- ["README.md", "lib/mix/tasks/compile.gizzard.ex"] do
      [_, compilers] = Regex.run(~r/\[compilers: (.+), \.\.\.\]/, File.read!(path))

      assert {[:phoenix_live_view | others], []} = Code.eval_string(compilers)
      assert others == Mix.compilers() ++ [:gizzard]
    end
  end

  test "the README's Dockerfile copies the assets before it compiles" do
    assert block("dockerfile", "COPY") =~ ~r/^COPY assets assets
RUN mix compile/m
  end
end
