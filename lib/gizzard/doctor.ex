defmodule Gizzard.Doctor do
  @moduledoc false
  # Every check of `mix gizzard.doctor`, in the order in which a person would fix them. A check says `ok` for what it
  # read or ran and no more, `fail` where that is enough to be sure, and `skip` with the reason where it is not.

  alias Gizzard.Doctor.Assets
  alias Gizzard.Doctor.Check
  alias Gizzard.Doctor.Dockerfile
  alias Gizzard.Doctor.Packages
  alias Gizzard.Doctor.Project
  alias Gizzard.Doctor.ServerRendering
  alias Gizzard.Info

  @doc """
  The checks of the application `app`, which is compiled. `unconfigured` is why `config/runtime.exs` could not be run,
  or `nil`.
  """
  @spec checks(atom(), Exception.t() | nil) :: [Check.t()]
  def checks(app, unconfigured) do
    Packages.checks() ++
      Assets.checks() ++
      runtime(unconfigured) ++
      Project.checks(app) ++
      ServerRendering.checks(app, Info.compiled(), Mix.env(), unconfigured == nil) ++
      Dockerfile.checks(ServerRendering.node?())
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
      ] ++ Dockerfile.checks(ServerRendering.node?())
  end

  @doc "The check of `config/runtime.exs`, which may only lack the variables of another machine."
  @spec runtime(Exception.t() | nil) :: [Check.t()]
  def runtime(nil), do: []

  def runtime(error) do
    # The first line only: an exception can quote a value.
    [first | _] = error |> Exception.message() |> String.split("\n")
    message = "the configuration did not load, so what it sets was not checked: #{first}"

    if error.__struct__ in [
         SyntaxError,
         TokenMissingError,
         MismatchedDelimiterError,
         CompileError
       ],
       do: [
         Check.fail("GZ825", message, "Fix config/runtime.exs.", file: "config/runtime.exs")
       ],
       else: [
         Check.skip(
           "GZ825",
           message,
           "If config/runtime.exs lacks an environment variable here, set it, and run mix gizzard.doctor again."
         )
       ]
  end
end
