doc = """
Installs Gizzard in a Phoenix application, with one island that shows it works.

    $ mix igniter.install gizzard
    $ mix igniter.install gizzard --ssr

The `igniter.install` command comes with the `igniter_new` archive (`mix archive.install hex igniter_new`), or with
Igniter as a dependency. The archive takes Igniter out of the project again when it is done, so to run the installer
again, for example to add `--ssr`, run the same command again. In a project that depends on Igniter,
`mix gizzard.install` does the same.

An application with the assets that `mix phx.new` generates is moved to Vite by `mix phoenix_vite.install`, which
this runs first. An application that already has a Vite configuration and a `package.json` in `assets/` keeps them.
With any other asset build it stops with `GZ703`, because something of that build would be lost. Without a router, an
endpoint, a LiveView socket or an entry file it stops with `GZ704`.

It changes Elixir files through their syntax tree, and `package.json` and `tsconfig.json` as data. In `app.js`, the
Vite configuration, `app.css` and `.gitignore` it adds lines only where it finds the text that they go beside.
Where it does not, it adds nothing to the file and prints the lines and where they go, and says at the end that
steps are left for you. A second run on a complete application changes nothing.

## When it stops

It says what it found and changes no file. `mix igniter.install` has added `gizzard` and `phoenix_vite` to `mix.exs`
and `mix.lock` by then, and they stay there. To take them out again, run
`mix igniter.remove gizzard phoenix_vite`, without a package that you had already.

`mix gizzard.install` then exits with status 1. `mix igniter.install` exits with 0, as it does for every package
whose installer stops, so a script must not take that for success. Run `mix gizzard.doctor` after it, which exits
with 1 while the setup is incomplete.

## Options

* `--ssr` - render islands on the server: `plug Gizzard.SSR` and an adapter for development and for production.
  A release then needs Node at run time.
"""

# The whole module is chosen here: a module body expands the macros of both branches of an `if`, and `use` of a
# module that is not there does not compile.
if Code.ensure_loaded?(Igniter) do
  defmodule Mix.Tasks.Gizzard.Install do
    @shortdoc "Installs Gizzard in a Phoenix application"
    @moduledoc doc

    use Igniter.Mix.Task

    alias Gizzard.Setup.Installer

    # So that Mix compiles this again when Igniter comes or goes, which changes a path dependency's build.
    @doc false
    def __mix_recompile__?, do: not Code.ensure_loaded?(Igniter)

    @impl Igniter.Mix.Task
    def info(_argv, _composing_task) do
      %Igniter.Mix.Task.Info{
        group: :gizzard,
        example: "mix igniter.install gizzard --ssr",
        schema: [ssr: :boolean],
        defaults: [ssr: false],
        adds_deps: [{:phoenix_vite, "~> 0.6"}]
      }
    end

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      Installer.run(igniter, ssr: igniter.args.options[:ssr])
    end

    # Igniter prints a refusal and returns `:issues`, which Mix takes for success. `mix igniter.install` calls
    # `igniter/1` and not this, and drops that value.
    @impl Mix.Task
    def run(argv) do
      with :issues <- super(argv), do: exit({:shutdown, 1})
    end
  end
else
  defmodule Mix.Tasks.Gizzard.Install do
    @shortdoc "Installs Gizzard in a Phoenix application"
    @moduledoc doc

    use Mix.Task

    @doc false
    def __mix_recompile__?, do: Code.ensure_loaded?(Igniter)

    @impl Mix.Task
    def run(_args) do
      Mix.raise(
        "gizzard GZ703: `mix gizzard.install` needs Igniter, which is not a dependency of this project. Expected " <>
          "{:igniter, \"~> 0.6\", only: [:dev, :test]} in deps. Run `mix igniter.install gizzard` instead, which " <>
          "brings Igniter with it, or add that line and run `mix deps.get`."
      )
    end
  end
end
