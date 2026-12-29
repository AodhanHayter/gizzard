defmodule Gizzard.VitePluginTest do
  # `gizzard/vite` inside an application's own Vite configuration, with the package where a Hex dependency is.
  # `npm run build` writes the plugin, as `mix test.all` does first.
  use ExUnit.Case, async: true

  alias Gizzard.TestApp.Compile

  @repository Path.expand("../..", __DIR__)

  # What `phoenix_vite` writes: the entries of the browser bundle at the top level, as a list.
  @config """
  import solid from "@solidjs/vite-plugin";
  import gizzard from "gizzard/vite";
  import { defineConfig } from "vite";

  export default defineConfig({
    logLevel: "silent",
    build: {
      manifest: true,
      rollupOptions: { input: ["js/app.js", "css/app.css"] },
      outDir: "../priv/static",
      emptyOutDir: true,
    },
    plugins: [gizzard(solid)],
  });
  """

  setup_all do
    # Outside the repository, so that nothing above `deps/gizzard` has a `node_modules`, as in an application.
    root = Path.join(System.tmp_dir!(), "gizzard_vite_#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf!(root) end)

    for {path, content} <- [
          {"assets/vite.config.mjs", @config},
          {"assets/js/app.js", "console.log('client only');\n"},
          {"assets/css/app.css", "body { margin: 0 }\n"},
          {"assets/public/robots.txt", "User-agent: *\n"},
          {"assets/solid/gizzard.gen.ts", "export const render = () => 'server only';\n"}
        ] do
      path = Path.join(root, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
    end

    package = Path.join(root, "deps/gizzard")
    File.mkdir_p!(Path.join(package, "priv"))
    File.cp!(Path.join(@repository, "package.json"), Path.join(package, "package.json"))
    File.cp_r!(Path.join(@repository, "priv/static"), Path.join(package, "priv/static"))

    # What npm makes of `file:../deps/gizzard` and of the peers: links.
    modules = Path.join(root, "assets/node_modules")
    File.mkdir_p!(Path.join(modules, "@solidjs"))
    File.ln_s!("../../deps/gizzard", Path.join(modules, "gizzard"))

    for name <- ["vite", "@solidjs/vite-plugin", "@solidjs/web", "solid-js"] do
      File.ln_s!(Compile.npm(name), Path.join(modules, name))
    end

    {output, status} =
      System.cmd("node", [Path.join(modules, "vite/bin/vite.js"), "build"],
        cd: Path.join(root, "assets"),
        stderr_to_stdout: true
      )

    %{root: root, output: output, status: status}
  end

  test "builds the server bundle from the registry alone", context do
    assert context.status == 0, context.output
    bundle = File.read!(Path.join(context.root, "priv/ssr/server.mjs"))

    assert bundle =~ "server only"
    refute bundle =~ "client only"
  end

  test "keeps the public files out of the server's directory", %{root: root, status: status} do
    assert status == 0
    assert File.exists?(Path.join(root, "priv/static/robots.txt"))
    refute File.exists?(Path.join(root, "priv/ssr/robots.txt"))
  end

  test "leaves the browser's entries to the application", %{root: root, status: status} do
    assert status == 0
    manifest = JSON.decode!(File.read!(Path.join(root, "priv/static/.vite/manifest.json")))

    assert Enum.sort(for {name, %{"isEntry" => true}} <- manifest, do: name) ==
             ["css/app.css", "js/app.js"]
  end
end
