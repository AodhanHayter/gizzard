defmodule Gizzard.TestApp.StaffLive do
  @moduledoc false
  # A form of an employee of whom a clerk may see only the name, the office and the desks, and may change everything.
  # `?role=admin` starts as an admin, who sees all of it. `#admin` and `#clerk` assign the form of the same record to
  # another actor.
  #
  # `#server` has, as JSON, the names of the last params and which of the stored values are still as they were. It
  # never has a value that a clerk may not see.
  use Phoenix.LiveView

  import Gizzard.TestApp.Islands

  alias Gizzard.TestApp.Employee

  @site [:name, :alarm]

  def mount(params, _session, socket) do
    employee =
      Ash.create!(
        Employee,
        %{
          name: "Ann",
          salary: "SECRET-salary",
          motto: "SECRET-motto",
          level: "m",
          remote: true,
          badges: ["key"],
          office: %{name: "Oslo", alarm: true},
          desks: [%{name: "one", alarm: true}, %{name: "two", alarm: true}],
          home: %{name: "SECRET-home", alarm: true},
          cabins: [%{name: "SECRET-cabin", alarm: true}]
        },
        actor: %{role: :admin}
      )

    {:ok,
     socket
     |> assign(id: employee.id, first: stored(employee.id), sent: [], saves: 0)
     |> show_to(if(params["role"] == "admin", do: :admin, else: :clerk))}
  end

  def handle_event("validate", %{"f" => params}, socket) do
    form = AshPhoenix.Form.validate(socket.assigns.form.source, params)
    {:noreply, assign(socket, form: to_form(form), sent: names(params))}
  end

  def handle_event("save", %{"f" => params}, socket) do
    socket = assign(socket, sent: names(params))

    case AshPhoenix.Form.submit(socket.assigns.form.source, params: params) do
      # The employee is read again: Ash gives what an action returns without the field policies of what is embedded.
      {:ok, _employee} ->
        {:noreply, socket |> update(:saves, &(&1 + 1)) |> show_to(socket.assigns.role)}

      {:error, form} ->
        {:noreply, assign(socket, form: to_form(form))}
    end
  end

  def handle_event("show_to", %{"role" => role}, socket),
    do: {:noreply, show_to(socket, String.to_existing_atom(role))}

  defp show_to(socket, role) do
    actor = %{role: role}

    form =
      Employee
      |> Ash.get!(socket.assigns.id, actor: actor)
      |> AshPhoenix.Form.for_update(:update, forms: [auto?: true], actor: actor, as: "f")
      |> to_form()

    assign(socket, role: role, form: form)
  end

  # Everything that is stored, each value by itself.
  defp stored(id) do
    employee = Ash.get!(Employee, id, actor: %{role: :admin})

    %{
      salary: employee.salary,
      motto: employee.motto,
      level: employee.level,
      remote: employee.remote,
      badges: employee.badges,
      office_alarm: employee.office.alarm,
      desk_alarms: Enum.map(employee.desks, & &1.alarm),
      home: Map.take(employee.home, @site),
      cabins: Enum.map(employee.cabins, &Map.take(&1, @site))
    }
  end

  defp server(assigns) do
    now = stored(assigns.id)
    changed = for {name, value} <- assigns.first, now[name] != value, do: name
    seen = Ash.get!(Employee, assigns.id, actor: %{role: :clerk})

    JSON.encode!(%{
      role: assigns.role,
      saves: assigns.saves,
      sent: assigns.sent,
      changed: Enum.sort(changed),
      name: seen.name,
      office: seen.office.name,
      desks: Enum.map(seen.desks, & &1.name)
    })
  end

  # The path of every param, such as `office.name`, without the markers of LiveView and AshPhoenix.
  defp names(params, path \\ "") do
    Enum.flat_map(Enum.sort(params), fn
      {"_" <> _marker, _value} -> []
      {name, value} when is_map(value) -> names(value, path <> name <> ".")
      {name, _value} -> [path <> name]
    end)
  end

  def render(assigns) do
    ~H"""
    <button
      :for={role <- ~w(admin clerk)}
      id={role}
      type="button"
      phx-click="show_to"
      phx-value-role={role}
    >
      {role}
    </button>
    <pre id="server">{server(assigns)}</pre>
    <.staff form={@form} phx-change="validate" phx-submit="save" />
    """
  end
end
