defmodule Mutants.Failures do
  @moduledoc false
  # Writes the name of each test that failed to the file that `run.mjs` reads. Without a file, no test ran.
  use GenServer

  def init(_options), do: {:ok, []}

  def handle_cast({:test_finished, %{state: {kind, _}} = test}, failed)
      when kind in [:failed, :invalid],
      do: {:noreply, ["#{inspect(test.module)} › #{test.name}" | failed]}

  def handle_cast({:suite_finished, _times}, failed) do
    File.write!(System.fetch_env!("MUTANT_FAILURES"), failed |> Enum.reverse() |> Enum.join("\n"))
    {:noreply, failed}
  end

  def handle_cast(_event, failed), do: {:noreply, failed}
end
