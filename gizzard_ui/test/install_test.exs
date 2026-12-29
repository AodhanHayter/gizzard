defmodule GizzardUI.InstallTest do
  # `mix gizzard_ui.add` in a new Phoenix application with Gizzard from Hex: what it writes compiles, type-checks and
  # works in a browser, and the application does not need the package to run.
  use ExUnit.Case, async: false

  @moduletag :install
  @moduletag timeout: 900_000

  @package Path.expand("..", __DIR__)
  @archives Path.expand("../../gizzard/tmp/mix_archives", __DIR__)
  @env [{"MIX_ARCHIVES", @archives}, {"MIX_ENV", nil}, {"MIX_BUILD_PATH", nil}]

  @page """
  defmodule MyAppWeb.HelloLive do
    use MyAppWeb, :live_view

    @plans [%{value: :basic, label: "Basic"}, %{value: :pro, label: "Pro"}]
    @cities [%{value: "oslo", label: "Oslo"}, %{value: "bern", label: "Bern"}]

    def mount(_params, _session, socket) do
      form = to_form(%{"plan" => :basic, "city" => nil}, as: "order")
      {:ok, assign(socket, form: form, plans: @plans, cities: @cities, saved: nil, open: false)}
    end

    def handle_event("change", %{"order" => params}, socket) do
      errors = if params["plan"] == "pro", do: [plan: {"is sold out", []}], else: []
      {:noreply, assign(socket, form: to_form(params, as: "order", errors: errors))}
    end

    def handle_event("save", %{"order" => params}, socket),
      do: {:noreply, assign(socket, saved: "\#{params["plan"]} to \#{params["city"]}")}

    def handle_event("open", _params, socket), do: {:noreply, assign(socket, open: true)}
    def handle_event("close", _params, socket), do: {:noreply, assign(socket, open: false)}

    def render(assigns) do
      ~H\"""
      <p id="saved">{@saved}</p>
      <.form for={@form} id="order" phx-change="change" phx-submit="save">
        <.select_field field={@form[:plan]} label="Plan" options={@plans} />
        <.combobox_field field={@form[:city]} label="City" options={@cities} />
        <button>Save</button>
      </.form>
      <button phx-click="open">Open</button>
      <.ui_dialog open={@open} title="Hello" on_close="close">
        <p id="inside">From LiveView</p>
      </.ui_dialog>
      \"""
    end
  end
  """

  test "the components work in a new application, which owns them" do
    app = new_app()

    before = mix!(app, ["gizzard_ui.add", "select", "slider"], 1)
    assert before =~ ~s|there is no component "slider". There are: combobox, dialog, select|
    refuses_what_is_not_its_own!(app)
    refute File.exists?(Path.join(app, "lib/my_app_web/components/ui"))
    refute File.read!(Path.join(app, "assets/package.json")) =~ "ui-sdk"

    first = mix!(app, ["gizzard_ui.add", "select"])
    assert first =~ "wrote assets/solid/UiSelect.tsx"
    refute first =~ "Still to do"

    # Changed by its owner, who then adds the others.
    label = Path.join(app, "assets/solid/ui/Labelled.tsx")
    File.write!(label, String.replace(File.read!(label), "gap-1", "gap-2"))
    second = mix!(app, ["gizzard_ui.add", "select", "combobox", "dialog"])
    assert second =~ "kept assets/solid/ui/Labelled.tsx"
    assert File.read!(label) =~ "gap-2"
    refute second =~ "Still to do"

    File.write!(Path.join(app, "lib/my_app_web/live/hello_live.ex"), @page)
    mix!(app, ["format", "--check-formatted"])
    mix!(app, ["compile", "--warnings-as-errors"])
    cmd!(app, "npm", ~w(--prefix assets exec tsc -- -p assets))
    in_browser!(app)

    # The package is there in development only.
    cmd!(app, "mix", ["compile", "--warnings-as-errors"], 0, [{"MIX_ENV", "prod"}])

    third = mix!(app, ["gizzard_ui.add", "select", "--force"])
    assert third =~ "wrote again assets/solid/ui/Labelled.tsx"
    assert File.read!(label) =~ "gap-1"
  end

  defp refuses_what_is_not_its_own!(app) do
    file = Path.join(app, "assets/solid/UiSelect.tsx")
    File.write!(file, "export default () => null;\n")
    refused = mix!(app, ["gizzard_ui.add", "select", "--force"], 1)
    assert refused =~ "not files of this package. Rename them: assets/solid/UiSelect.tsx"
    assert File.read!(file) == "export default () => null;\n"
    File.rm!(file)

    core = Path.join(app, "lib/my_app_web/components/core_components.ex")
    source = File.read!(core)
    own = "  def select_field(assigns), do: ~H\"\"\n\n  def translate_error("
    File.write!(core, String.replace(source, "  def translate_error(", own, global: false))
    refused = mix!(app, ["gizzard_ui.add", "select"], 1)
    assert refused =~ "MyAppWeb.CoreComponents has a select_field/1 of its own"
    File.write!(core, source)
  end

  defp new_app do
    for {name, version} <- [{"phx_new", "1.8.19"}, {"igniter_new", "0.5.35"}],
        not File.exists?(Path.join(@archives, "#{name}-#{version}")) do
      File.mkdir_p!(@archives)
      mix!(@archives, ["archive.install", "hex", name, version, "--force"])
    end

    # Outside this repository, whose `node_modules` would hide a package that the application lacks.
    parent = Path.join(System.tmp_dir!(), "gizzard_ui_#{System.os_time(:millisecond)}")
    File.mkdir_p!(parent)
    # macOS links the temporary directory, and Vite compares real paths.
    {real, 0} = System.cmd("pwd", ["-P"], cd: parent)
    parent = String.trim(real)

    mix!(parent, ~w(phx.new my_app --no-version-check --no-install --no-ecto))
    app = Path.join(parent, "my_app")
    mix!(app, ~w(igniter.install gizzard --ssr --yes))

    project = Path.join(app, "mix.exs")
    line = "{:gizzard_ui, path: #{inspect(@package)}, only: :dev, runtime: false},"
    changed = String.replace(File.read!(project), "{:gizzard, ", line <> "\n      {:gizzard, ")
    File.write!(project, changed)
    mix!(app, ["deps.get"])
    mix!(app, ["format", "mix.exs"])
    app
  end

  defp in_browser!(app) do
    server =
      Port.open({:spawn_executable, System.find_executable("mix")}, [
        :binary,
        :stderr_to_stdout,
        args: ["phx.server"],
        cd: app,
        env:
          for({name, value} <- @env, do: {to_charlist(name), value && to_charlist(value)})
          |> Enum.map(fn {name, value} -> {name, value || false} end)
      ])

    {:os_pid, pid} = Port.info(server, :os_pid)
    on_exit(fn -> System.cmd("kill", [to_string(pid)], stderr_to_stdout: true) end)
    script = Path.join(__DIR__, "install.mjs")
    assert cmd!(@package, "node", [script]) =~ "the components work"
    System.cmd("kill", [to_string(pid)])
  end

  defp mix!(directory, arguments, status \\ 0), do: cmd!(directory, "mix", arguments, status)

  defp cmd!(directory, program, arguments, status \\ 0, env \\ []) do
    {output, code} =
      System.cmd(program, arguments, cd: directory, env: @env ++ env, stderr_to_stdout: true)

    assert code == status,
           "#{program} #{Enum.join(arguments, " ")} exited with #{code}:\n#{output}"

    output
  end
end
