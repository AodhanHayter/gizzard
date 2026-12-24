defmodule Gizzard.Info do
  @moduledoc """
  The island declarations of an application, as plain `Gizzard.Island` structs.
  """

  alias Gizzard.Island

  @doc "Every island that `app` declares, sorted by name. The application must be compiled."
  @spec islands(Application.app()) :: [Island.t()]
  def islands(app) do
    case Application.load(app) do
      :ok -> :ok
      {:error, {:already_loaded, ^app}} -> :ok
      {:error, reason} -> raise ArgumentError, cannot_load(app, reason)
    end

    app |> Application.spec(:modules) |> of_modules()
  end

  defp cannot_load(app, reason) do
    "gizzard GZ503: cannot load the application #{inspect(app)}: #{inspect(reason)}. Pass the name of a " <>
      "compiled application, such as Gizzard.Info.islands(:my_app)."
  end

  @doc false
  # The islands of these modules, for a compiler that runs before the application's `.app` file is written.
  @spec of_modules([module]) :: [Island.t()]
  def of_modules(modules) do
    modules
    |> Enum.filter(&(Code.ensure_loaded?(&1) and function_exported?(&1, :__gizzard__, 0)))
    |> Enum.flat_map(& &1.__gizzard__())
    |> Enum.sort_by(&{&1.name, &1.module})
  end

  @doc false
  # The islands of the Mix project's compiled modules.
  @spec compiled() :: [Island.t()]
  def compiled do
    path = Mix.Project.compile_path()
    Code.prepend_path(path)

    path
    |> Path.join("*.beam")
    |> Path.wildcard()
    |> Enum.map(&(&1 |> Path.basename(".beam") |> String.to_atom()))
    |> of_modules()
  end
end
