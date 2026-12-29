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
With any other asset build it stops with `GZ703`, because something of that build would be lost, and also where a build
with Vite could delete files of yours. Without a router, an endpoint, a LiveView socket or an entry file it stops with
`GZ704`, and where it cannot write to a file or a directory with `GZ705`. In an umbrella it runs in the web
application, and stops with `GZ704` unless that has a link to the umbrella's `config/`:
[Getting started](getting-started.md#umbrellas) has the steps.

It changes Elixir files through their syntax tree, and `package.json` and `tsconfig.json` as data. In `app.js`, the
Vite configuration, `app.css` and `.gitignore` it adds lines only where it finds the text that they go beside.
Where it does not, it adds nothing to the file and prints the lines and where they go, and says at the end that
steps are left for you. A second run on a complete application changes nothing.

## When it stops

It says what it found, changes no file and exits with status 1. If `mix igniter.install` ran it, the other packages of
that command are not set up either. That command may have added packages to `mix.exs` and `mix.lock` before, such as
`gizzard` and `phoenix_vite`. To undo that, remove the two from `deps` in `mix.exs` and run
`mix deps.unlock --unused`. Or restore both files from version control, if you had committed them.

If another package stops `mix igniter.install`, or one that runs this installer inside its own, that command exits with
status 0 although nothing was installed. So a script should run `mix gizzard.doctor` after it, which then exits with 1.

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

    # It does not. But Igniter would refuse with a status of 0, and this refuses with 1.
    @impl Igniter.Mix.Task
    def supports_umbrella?, do: true

    @impl Igniter.Mix.Task
    def igniter(igniter) do
      igniter |> Installer.run(ssr: igniter.args.options[:ssr]) |> end_refused(igniter.issues)
    end

    # `mix igniter.install` prints the issues of an installer and exits with 0. One issue keeps it from writing what
    # any installer changed, so ending here loses only the messages of the installers after this one. A task that
    # composes this, and `Igniter.Test`, read the issues instead.
    defp end_refused(%{issues: issues, parent: parent} = igniter, before) do
      if issues == before or parent != nil or igniter.assigns[:test_mode?],
        do: igniter,
        else: issues |> Enum.reverse() |> Enum.map_join("\n\n", &text/1) |> Mix.raise()
    end

    defp text(issue) when is_exception(issue), do: Exception.message(issue)
    defp text(issue), do: issue

    # For a write that fails although GZ705 found nothing, such as on a full disk. Igniter prints it and returns
    # `:issues`, which Mix takes for success. `mix igniter.install` does not call this.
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
