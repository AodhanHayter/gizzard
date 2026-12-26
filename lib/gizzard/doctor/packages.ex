defmodule Gizzard.Doctor.Packages do
  @moduledoc false
  # The versions of what an island runs on, in Elixir and in `assets/node_modules`.

  alias Gizzard.Doctor.Check
  alias Gizzard.Setup.JsonFiles

  @spec checks() :: [Check.t()]
  def checks,
    do: [elixir(), live_view(), live_view_client(), node_js(), gizzard_package()] ++ solid()

  defp elixir do
    version = System.version()

    Check.that(
      Version.match?(version, "~> 1.20"),
      "GZ801",
      {"Elixir #{version}", "Elixir is #{version}, and Gizzard needs 1.20 or later",
       "Upgrade Elixir to 1.20."}
    )
  end

  defp live_view do
    version = app_version(:phoenix_live_view)

    Check.that(
      version != nil and Version.match?(version, "~> 1.2", allow_pre: true),
      "GZ802",
      {"LiveView #{version}",
       "LiveView is #{version || "not there"}, and Gizzard needs 1.2 or later",
       ~s|Ask for {:phoenix_live_view, "~> 1.2"} in mix.exs and run mix deps.get.|}
    )
  end

  defp app_version(app) do
    _ = Application.load(app)
    version = Application.spec(app, :vsn)
    version && to_string(version)
  end

  defp live_view_client do
    elixir = app_version(:phoenix_live_view)
    client = installed("assets/node_modules/phoenix_live_view")

    Check.that(
      client == elixir,
      "GZ803",
      {"the LiveView JavaScript client is #{client}, as the server",
       "the LiveView JavaScript client is #{client || "not installed"}, and the server is #{elixir}",
       ~s|Ask for "phoenix_live_view": "file:../deps/phoenix_live_view" in assets/package.json and run | <>
         "npm --prefix assets install."},
      file: "assets/package.json"
    )
  end

  defp node_js do
    case System.find_executable("node") && System.cmd("node", ["--version"]) do
      {"v" <> version, 0} ->
        version = String.trim(version)

        Check.that(
          Version.match?(version, ">= 24.0.0"),
          "GZ804",
          {"Node #{version}", "Node is #{version}, and Gizzard needs 24 or later",
           "Install Node 24."}
        )

      _ ->
        Check.fail("GZ804", "there is no node on PATH", "Install Node 24.")
    end
  end

  # npm links a `file:` dependency. A copy would keep the old JavaScript after `mix deps.update`.
  defp gizzard_package do
    path = "assets/node_modules/gizzard"
    wanted = app_version(:gizzard)

    case {File.read_link(path), installed(path)} do
      {{:ok, _}, ^wanted} ->
        Check.ok("GZ805", "the npm package gizzard is the dependency's, version #{wanted}")

      {{:ok, _}, found} ->
        Check.fail(
          "GZ805",
          "the npm package gizzard is version #{found || "unknown"}, and the dependency is #{wanted}",
          "Name the dependency's directory in assets/package.json, such as file:../deps/gizzard, and run " <>
            "npm --prefix assets install."
        )

      {_, nil} ->
        Check.fail(
          "GZ805",
          "the npm package gizzard is not installed",
          ~s|Ask for "gizzard": "file:../deps/gizzard" in assets/package.json and run npm --prefix assets install.|,
          file: "assets/package.json"
        )

      {_, _} ->
        Check.fail(
          "GZ805",
          "npm copied the package gizzard, so it stays as it is when the dependency changes",
          "Remove install-links from .npmrc, delete assets/node_modules/gizzard and run npm --prefix assets install.",
          file: "assets/.npmrc"
        )
    end
  end

  defp installed(directory) do
    with {:ok, content} <- File.read(Path.join(directory, "package.json")),
         {:ok, package} <- JsonFiles.decode(content) do
      JsonFiles.get(package, "version")
    else
      _ -> nil
    end
  end

  # Two runtimes of Solid do not see each other's signals, so each package must be there once.
  defp solid do
    Enum.map(["solid-js", "@solidjs/web"], fn name ->
      case copies(name) do
        [] ->
          Check.fail(
            "GZ806",
            "#{name} is not installed",
            ~s|Ask for "#{name}": "^2.0.6" in assets/package.json and run npm --prefix assets install.|,
            file: "assets/package.json"
          )

        [version] ->
          Check.that(
            Version.match?(version, "~> 2.0 and >= 2.0.6"),
            "GZ806",
            {"one copy of #{name}, #{version}",
             "#{name} is #{version}, and Gizzard needs 2.0.6 or later",
             ~s|Ask for "#{name}": "^2.0.6" in assets/package.json and run npm --prefix assets install.|},
            file: "assets/package.json"
          )

        versions ->
          Check.fail(
            "GZ806",
            "#{length(versions)} copies of #{name} are installed (#{Enum.join(versions, ", ")})",
            "Run npm --prefix assets ls #{name}, then remove the package that brings the other copy."
          )
      end
    end)
  end

  # Every place where npm and a linked package keep packages. One directory that two links reach is one copy. A
  # checkout of Gizzard has development packages of its own, which `gizzard()` leaves out of the bundle.
  defp copies(name) do
    [
      "assets/node_modules",
      "assets/node_modules/*/node_modules",
      "assets/node_modules/@*/*/node_modules",
      "node_modules",
      "deps/*/node_modules"
    ]
    |> Enum.flat_map(&Path.wildcard(Path.join([&1, name, "package.json"])))
    |> Enum.reject(&(&1 =~ ~r{^(assets/node_modules|deps)/gizzard/}))
    |> Enum.uniq_by(&File.stat!(&1).inode)
    |> Enum.map(&installed(Path.dirname(&1)))
    |> Enum.sort()
  end
end
