defmodule Gizzard.VitePluginTest do
  # `gizzard/vite` inside an application's own Vite configuration. `npm run build` writes the plugin, as
  # `mix test.all` does first.
  use ExUnit.Case, async: true

  # Under the repository, so that Node resolves `gizzard/vite` and its peers from here.
  @root Path.expand("../../tmp/vite_plugin_test", __DIR__)

  # What `phoenix_vite` writes: the entries of the browser bundle at the top level, as a list.
  @config """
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
    plugins: [gizzard()],
  });
  """

  setup_all do
    File.rm_rf!(@root)

    for {path, content} <- [
          {"assets/vite.config.mjs", @config},
          {"assets/js/app.js", "console.log('client only');\n"},
          {"assets/css/app.css", "body { margin: 0 }\n"},
          {"assets/public/robots.txt", "User-agent: *\n"},
          {"assets/solid/gizzard.gen.ts", "export const render = () => 'server only';\n"}
        ] do
      path = Path.join(@root, path)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, content)
    end

    vite = Path.expand("../../node_modules/vite/bin/vite.js", __DIR__)

    {output, status} =
      System.cmd("node", [vite, "build"],
        cd: Path.join(@root, "assets"),
        stderr_to_stdout: true
      )

    %{output: output, status: status}
  end

  test "builds the server bundle from the registry alone", %{output: output, status: status} do
    assert status == 0, output
    bundle = File.read!(Path.join(@root, "priv/ssr/server.mjs"))

    assert bundle =~ "server only"
    refute bundle =~ "client only"
  end

  test "keeps the public files out of the server's directory", %{status: status} do
    assert status == 0
    assert File.exists?(Path.join(@root, "priv/static/robots.txt"))
    refute File.exists?(Path.join(@root, "priv/ssr/robots.txt"))
  end

  test "leaves the browser's entries to the application", %{status: status} do
    assert status == 0
    manifest = JSON.decode!(File.read!(Path.join(@root, "priv/static/.vite/manifest.json")))

    assert Enum.sort(for {name, %{"isEntry" => true}} <- manifest, do: name) ==
             ["css/app.css", "js/app.js"]
  end
end
