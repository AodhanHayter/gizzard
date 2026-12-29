defmodule Gizzard.OldestDeps do
  @moduledoc false
  # Applications for `GIZZARD_DEPS=oldest`, which mix.exs explains. Each has the oldest versions in its `mix.lock`, as
  # an application that has not been updated, and Gizzard's own requirements then have to allow them.

  import ExUnit.Assertions, only: [assert: 1]

  alias Gizzard.InstallApp

  @example "tmp/oldest/demo"

  # `mix phx.new` writes its files for this one.
  @generated [phoenix_html: "4.1.0"]

  # The oldest that Ash takes, where it asks for more than Gizzard does.
  @with_ash [ecto: "3.14.0", decimal: "3.0.0", telemetry: "1.2.0", igniter: "0.6.29"]

  @doc "Whether this run is one with the oldest versions."
  def on?, do: Gizzard.MixProject.tmp() == "tmp/oldest"

  @doc "Writes a copy of the example application that has the oldest versions."
  def example! do
    File.rm_rf!(@example)

    {files, 0} =
      System.cmd("git", ~w(ls-files --cached --others --exclude-standard), cd: "../examples/demo")

    for path <- String.split(files, "\n", trim: true), path != "mix.lock" do
      target = Path.join(@example, path)
      File.mkdir_p!(Path.dirname(target))
      File.cp!(Path.join("../examples/demo", path), target)
    end

    InstallApp.vendor!(@example)
    InstallApp.replace!(@example, "mix.exs", ~s|path: "../../gizzard"|, ~s|path: "deps/gizzard"|)
    package = "assets/package.json"
    InstallApp.replace!(@example, package, "file:../../../gizzard", "file:../deps/gizzard")

    lock!(@example, [:ash, :ash_phoenix, :phoenix_ecto], @with_ash)
  end

  @doc """
  Makes what `mix phx.new` wrote for the newest Phoenix fit an older one: any version of the same major version of each
  package, and what Phoenix 1.7 and its Plug write differently. Then locks the oldest versions of what Gizzard asks
  for, of the packages in `more`, and of `newer` as it is given.
  """
  def lock!(app, more \\ [], newer \\ []) do
    InstallApp.replace!(app, "mix.exs", "listeners: [Phoenix.CodeReloader]", "listeners: []")
    [web] = Path.wildcard(Path.join(app, "lib/*_web.ex"))
    formats = "use Phoenix.Controller, formats: [:html, :json]"
    InstallApp.replace!(app, Path.relative_to(web, app), formats, formats <> ", layouts: []")
    prod = InstallApp.read!(app, "config/prod.exs")

    hosts =
      String.replace(prod, ~r/exclude: \[\s+#[^\n]*\s+hosts: (\[.*?\])\s+\]/, "exclude: \\1")

    assert hosts != prod
    InstallApp.write!(app, "config/prod.exs", hosts)
    content = InstallApp.read!(app, "mix.exs")
    any = String.replace(content, ~r/(\{:\w+, "~> [1-9]\d*)\.[\d.]+"/, ~s|\\1.0"|)

    versions = versions(any, more, newer)
    names = Enum.map_join(versions, "|", &elem(&1, 0))
    pins = for {name, version} <- versions, do: ~s|      {:#{name}, "== #{version}"},\n|

    pinned =
      any
      |> String.replace(~r/^ *\{:(?:#{names}), .*\n/m, "")
      |> String.replace("defp deps do\n    [\n", "defp deps do\n    [\n#{pins}")

    InstallApp.write!(app, "mix.exs", pinned)
    InstallApp.mix!(app, ["deps.get"])
    InstallApp.write!(app, "mix.exs", any)
  end

  defp versions(mix_exs, more, newer) do
    # An application without a database has no Ecto.
    ecto = if mix_exs =~ "ecto", do: [:ecto, :decimal], else: []
    names = [:phoenix, :phoenix_live_view, :phoenix_html, :plug, :lazy_html, :telemetry, :igniter]

    Gizzard.MixProject.oldest()
    |> Keyword.take(names ++ ecto ++ more)
    |> Keyword.merge(@generated ++ newer)
  end

  @doc """
  Fails if something has replaced a version that `lock!/3` locked. `mix igniter.install` starts with
  `mix deps.update igniter`, which also takes newer versions of what its dependencies share with the application.
  """
  def assert_locked(app) do
    lock = InstallApp.read!(app, "mix.lock")
    versions = versions(InstallApp.read!(app, "mix.exs"), [], [])

    for {name, version} <- Keyword.drop(versions, [:igniter, :plug, :telemetry, :decimal]),
        do: assert(lock =~ ~s|{:hex, :#{name}, "#{version}"|)
  end
end
