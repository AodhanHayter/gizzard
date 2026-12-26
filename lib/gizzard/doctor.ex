defmodule Gizzard.Doctor do
  @moduledoc false
  # Every check of `mix gizzard.doctor`, in the order in which a person would fix them.

  alias Gizzard.Doctor.Assets
  alias Gizzard.Doctor.Check
  alias Gizzard.Doctor.Dockerfile
  alias Gizzard.Doctor.Packages
  alias Gizzard.Doctor.Project
  alias Gizzard.Doctor.ServerRendering
  alias Gizzard.Info

  @doc "The checks of the application `app`, which is compiled and configured."
  @spec checks(atom()) :: [Check.t()]
  def checks(app) do
    project = Project.checks(app)
    server = ServerRendering.checks(app, Info.compiled())

    Packages.checks() ++
      Assets.checks() ++ project ++ server ++ Dockerfile.checks(renders?(server))
  end

  @doc "The checks that need no compiled application."
  @spec uncompiled(String.t()) :: [Check.t()]
  def uncompiled(error) do
    Packages.checks() ++
      Assets.checks() ++
      [
        Check.fail(
          "GZ823",
          "the application does not compile, so its declarations and configuration were not checked: #{error}",
          "Run mix compile, fix what it says, and run mix gizzard.doctor again."
        )
      ] ++ Dockerfile.checks(false)
  end

  # Whether a router has the plug: the line with code GZ817 that says it has read it.
  defp renders?(server),
    do: Enum.any?(server, &match?(%Check{code: "GZ817", status: :ok, read: "" <> _}, &1))
end
