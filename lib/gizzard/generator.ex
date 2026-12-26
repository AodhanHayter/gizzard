defmodule Gizzard.Generator do
  @moduledoc false
  # What `mix gizzard.gen.island` writes: a declaration before the `end` of the islands module, and a component that
  # uses its generated props type. Without Igniter, which the `igniter_new` archive takes out of a project again.

  @scalars %{
    "string" => ":string",
    "boolean" => ":boolean",
    "integer" => ":integer",
    "float" => ":float",
    "atom" => ":atom",
    "date" => "Date",
    "time" => "Time",
    "datetime" => "DateTime",
    "naive_datetime" => "NaiveDateTime",
    "decimal" => "Decimal",
    "uri" => "URI",
    "map" => ":map",
    "list" => ":list",
    "any" => ":any"
  }

  @reserved ~w(id class ssr children after and catch do else end false fn in nil not or rescue true when)

  # A call `<.name>` is a call `name(assigns)`, which one of these would answer or refuse: what is imported everywhere
  # with one argument, the words of a definition, and what `use Gizzard` declares with.
  @imported for {name, arity} <- Kernel.__info__(:functions) ++ Kernel.__info__(:macros),
                arity == 1 or String.starts_with?(Atom.to_string(name), "def"),
                uniq: true,
                do: Atom.to_string(name)
  @special for {name, _} <- Kernel.SpecialForms.__info__(:macros), do: Atom.to_string(name)
  @unusable Enum.uniq(@imported ++ @special ++ ~w(attr slot solid event push))

  @type attr :: {String.t(), {:required | :nullable, String.t()}}

  @doc "The type names that `name:type` takes."
  @spec types() :: [String.t()]
  def types, do: @scalars |> Map.keys() |> Enum.sort()

  @doc "Checks a name of an island or an attribute. `what` begins the message."
  @spec name(String.t(), String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def name(what, name) do
    cond do
      not Regex.match?(~r/^[a-z][a-z0-9_]*$/, name) ->
        {:error,
         "#{what} #{inspect(name)} is not a name of lowercase letters, digits and underscores, which begins with a letter"}

      name in @reserved ->
        {:error, "#{what} #{inspect(name)} is a word that Elixir or Gizzard keeps for itself"}

      true ->
        {:ok, name}
    end
  end

  @doc "Checks the name of an island, which becomes a function component."
  @spec island(String.t()) :: {:ok, String.t()} | {:error, String.t()}
  def island(name) when name in @unusable do
    {:error,
     "the island #{inspect(name)} has the name of something in Elixir or Gizzard that <.#{name}> would clash " <>
       "with. Choose another name, such as #{name}_card"}
  end

  def island(name), do: name("the island", name)

  @doc "Reads `name:type`, `name:list:type`, `name:map:type` or `name:nullable:type`."
  @spec attribute(String.t()) :: {:ok, attr()} | {:error, String.t()}
  def attribute(argument) do
    with [name | type] <- String.split(argument, ":"),
         {:ok, name} <- name("the attribute", name),
         {:ok, type} <- type(type) do
      {:ok, {name, type}}
    else
      :error ->
        {:error,
         "#{inspect(argument)} is not name:type. The types are #{Enum.join(types(), ", ")}, and list:type, " <>
           "map:type and nullable:type of them. Declare a stream, a form, an upload, a struct or a map of fields " <>
           "by hand"}

      error ->
        error
    end
  end

  defp type([scalar]) when is_map_key(@scalars, scalar), do: {:ok, {:required, @scalars[scalar]}}

  defp type([wrapper, scalar]) when wrapper in ["list", "map"] and is_map_key(@scalars, scalar),
    do: {:ok, {:required, "{:#{wrapper}, #{@scalars[scalar]}}"}}

  defp type(["nullable", scalar]) when is_map_key(@scalars, scalar),
    do: {:ok, {:nullable, @scalars[scalar]}}

  defp type(_), do: :error

  @doc "The declaration of the island, without indentation. `component` is its file, from the project."
  @spec declaration(String.t(), [attr()], String.t()) :: String.t()
  def declaration(name, attrs, component) do
    lines =
      Enum.map(attrs, fn
        {attr, {:required, type}} -> "attr :#{attr}, #{type}, required: true"
        {attr, {:nullable, type}} -> "attr :#{attr}, #{type}, default: nil"
      end)

    Enum.join([~s|@doc "Renders #{component}."|] ++ lines ++ ["solid :#{name}"], "\n")
  end

  @doc "The component: each prop in a list, typed by the generated interface."
  @spec component(String.t(), [attr()]) :: String.t()
  def component(name, attrs) do
    component = Macro.camelize(name)

    body =
      case attrs do
        [] ->
          "  return <p>#{name}</p>;"

        _ ->
          rows =
            Enum.map_join(attrs, "\n", fn {attr, type} ->
              "      <dt>#{attr}</dt>\n      <dd>{#{shown(attr, type)}}</dd>"
            end)

          "  return (\n    <dl>\n#{rows}\n    </dl>\n  );"
      end

    argument = if attrs == [], do: "_props", else: "props"

    """
    import type { #{component}Props } from "./gizzard.gen";

    export default function #{component}(#{argument}: #{component}Props) {
    #{body}
    }
    """
  end

  # JSX shows a string as it is, and nothing of a boolean or an object.
  defp shown(attr, {_, ":string"}), do: "props.#{attr}"
  defp shown(attr, _), do: "JSON.stringify(props.#{attr})"

  @doc """
  The source with the declaration before the `end` of `defmodule module`. `:error` if the source does not define it.
  """
  @spec insert(String.t(), module(), String.t()) :: {:ok, String.t()} | :error
  def insert(source, module, declaration) do
    with {:ok, ast} <- Code.string_to_quoted(source, columns: true, token_metadata: true),
         [line: line, column: column] <-
           Keyword.take(ending(ast, Elixir, module) || [], [:line, :column]) do
      {before, rest} = source |> String.split("\n") |> Enum.split(line - 1)
      indent = String.duplicate(" ", column + 1)

      added =
        declaration |> String.split("\n") |> Enum.map(&String.trim_trailing(indent <> &1))

      blank = if before != [] and String.trim(List.last(before)) != "", do: [""], else: []

      {:ok, Enum.join(before ++ blank ++ added ++ rest, "\n")}
    else
      _ -> :error
    end
  end

  # The position of the `end` of the module's `defmodule`, which may be inside another one.
  defp ending({:defmodule, meta, [{:__aliases__, _, parts}, [{_, body}]]}, outer, module) do
    name = Module.concat([outer | parts])
    if name == module, do: meta[:end], else: ending(body, name, module)
  end

  defp ending({:__block__, _, expressions}, outer, module),
    do: Enum.find_value(expressions, &ending(&1, outer, module))

  defp ending(_, _, _), do: nil
end
