defmodule Gizzard.Install.GeneratorTest do
  # `mix gizzard.gen.island` in a generated application: what it writes compiles, type-checks and renders.
  # `mix test.install` runs it, with the network, and it needs ports 4000 and 5173.
  use ExUnit.Case, async: false

  alias Gizzard.InstallApp

  @moduletag :install
  @moduletag timeout: 1_200_000

  test "a generated island compiles, type-checks and renders, and a taken name writes nothing" do
    # Without Ecto, so that the application's own tests run: there is no database here.
    app = InstallApp.new!("generator", ["--no-ecto"])
    InstallApp.vendor!(app)
    InstallApp.mix!(app, ["igniter.install", "gizzard@path:deps/gizzard", "--ssr", "--yes"])
    # The application's own tests render its layout, on a checkout whose assets were never built.
    InstallApp.mix!(app, ["test"])

    output =
      InstallApp.mix!(
        app,
        ~w(gizzard.gen.island price_tag label:string cents:integer tags:list:string
                              note:nullable:string at:date paid:boolean)
      )

    assert output =~
             "Declared <.price_tag> in lib/my_app_web/islands.ex and wrote assets/solid/PriceTag.tsx."

    assert InstallApp.read!(app, "assets/solid/gizzard.gen.ts") =~
             "export interface PriceTagProps"

    # A second island, without attributes, under a name of two words.
    InstallApp.mix!(app, ["gizzard.gen.island", "site_logo"])

    InstallApp.replace!(
      app,
      "lib/my_app_web/live/hello_live.ex",
      "<.hello name={@name} />",
      ~s|<.hello name={@name} />\n    <.price_tag label="Tea" cents={250} tags={["hot"]} at={~D[2026-01-02]} paid={false} />\n    <.site_logo />|
    )

    InstallApp.mix!(app, ["format", "--check-formatted", "lib/my_app_web/islands.ex"])
    InstallApp.mix!(app, ["compile", "--warnings-as-errors"])
    InstallApp.tsc!(app)

    server =
      InstallApp.serve!(System.find_executable("mix"), ["phx.server"], app, [4000, 5173])

    InstallApp.browser!("http://localhost:4000/gizzard", %{
      island: "hello",
      text: "Hello, Gizzard!",
      click: ["Clicked 0 times", "Clicked 1 times"],
      ssr: true
    })

    page = InstallApp.cmd!("curl", ["-s", "http://localhost:4000/gizzard"], app)
    # What the server render of the generated component holds.
    assert page =~ ~r/<solid-island ssr[^>]*data-name="price_tag"/
    assert page =~ "Tea"
    assert page =~ "[&quot;hot&quot;]" or page =~ ~s|["hot"]|
    assert page =~ ~r/<solid-island ssr[^>]*data-name="site_logo"/

    refute InstallApp.stop!(server) =~ "gizzard GZ"

    before = InstallApp.snapshot(app)

    for {arguments, reason} <- [
          {~w(price_tag), "GZ902: <.price_tag> is already declared"},
          {~w(link), "GZ902: <.link> would clash with the component of Phoenix.Component"},
          {~w(header),
           "GZ902: <.header> would clash with the component of MyAppWeb.CoreComponents"},
          {~w(Card), "GZ901: the island \"Card\" is not a name"},
          {~w(card size:huge), "GZ901: \"size:huge\" is not name:type"}
        ] do
      {output, status} = InstallApp.run(app, "mix", ["gizzard.gen.island" | arguments])
      assert status != 0
      assert output =~ reason
    end

    assert InstallApp.snapshot(app) == before
  end
end
