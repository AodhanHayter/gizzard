defmodule Gizzard.Doctor.Check do
  @moduledoc false
  # One line of `mix gizzard.doctor`. `read` names the file of a check that only reads it: such a check says what
  # the file holds, and nothing about what happens when the application runs.

  @enforce_keys [:status, :code, :message]
  defstruct [:status, :code, :message, :fix, :file, :line, :read]

  @type t :: %__MODULE__{
          status: :ok | :fail | :skip,
          code: String.t(),
          message: String.t(),
          fix: String.t() | nil,
          file: String.t() | nil,
          line: pos_integer() | nil,
          read: String.t() | nil
        }

  @spec ok(String.t(), String.t(), keyword()) :: t()
  def ok(code, message, options \\ []), do: new(:ok, code, message, options)

  @spec fail(String.t(), String.t(), String.t(), keyword()) :: t()
  def fail(code, message, fix, options \\ []),
    do: new(:fail, code, message, Keyword.put(options, :fix, fix))

  @doc "A check that could not be made, with what to do to make it."
  @spec skip(String.t(), String.t(), String.t(), keyword()) :: t()
  def skip(code, message, fix, options \\ []),
    do: new(:skip, code, message, Keyword.put(options, :fix, fix))

  defp new(status, code, message, options),
    do: struct!(__MODULE__, [status: status, code: code, message: message] ++ options)

  @doc "`ok` if `holds?`, and else a failure with `fix`."
  @spec that(boolean(), String.t(), {String.t(), String.t(), String.t()}, keyword()) :: t()
  def that(holds?, code, {good, bad, fix}, options \\ []) do
    if holds?, do: ok(code, good, options), else: fail(code, bad, fix, options)
  end

  @doc "The number of the first line of `content` that matches, or `nil`."
  @spec line(String.t() | nil, Regex.t()) :: pos_integer() | nil
  def line(nil, _), do: nil

  def line(content, regex) do
    index = content |> String.split("\n") |> Enum.find_index(&Regex.match?(regex, &1))
    index && index + 1
  end
end
