defmodule Gizzard.Declaration do
  @moduledoc false
  # What `attr`, `slot` and `solid` do while a declaration module's body runs: keep the attributes of the next
  # island, check them, lower their types to LiveView's and build the `%Gizzard.Island{}`.

  alias Gizzard.Fields
  alias Gizzard.Island
  alias Gizzard.Island.Prop

  @scalars [:string, :boolean, :integer, :float, :atom]
  @plain @scalars ++ [:map, :list, :any, :upload]
  # Structs that are types of their own, so they name no fields.
  @whole_structs [Date, Time, DateTime, NaiveDateTime, Decimal, URI, Phoenix.LiveView.JS]
  @wrappers [:list, :map, :nullable, :page, :async, :stream]
  # Types of an ordinary component's attribute. Nothing of them can cross to a browser.
  @live_only [:global, :fun]
  @reserved [:id, :class, :ssr]

  @types """
  :string, :integer, :boolean, :float, :atom, Date, Time, DateTime, NaiveDateTime, Decimal, URI, :map, :list,
  :any, %{field: type}, {Module, [:field]}, an Ash resource, a Gizzard.Type, {:list, type}, {:map, type},
  {:nullable, type}, {:page, type} or {:async, type}\
  """

  def __setup__(module) do
    for attribute <- [:gizzard_attrs, :gizzard_slots, :gizzard_islands],
        do: Module.register_attribute(module, attribute, accumulate: true)
  end

  def __attr__(env, name, type, opts) do
    if Module.get_attribute(env.module, :gizzard_in_slot) do
      {type, opts}
    else
      {key, opts} = Keyword.pop(opts, :key, :id)

      with {part, advice} <- unknown(type) do
        error!(env, env.line, "GZ102", """
        attr #{inspect(name)} has type #{inspect(type)}, in which #{inspect(part)} is not a type.

        #{advice}
        """)
      end

      if not is_atom(key) do
        error!(env, env.line, "GZ102", """
        attr #{inspect(name)} has key: #{inspect(key)}. The key names the field that identifies a row, as an
        atom: key: :code
        """)
      end

      attr = %{name: name, type: type, key: key, opts: opts, line: env.line}
      Module.put_attribute(env.module, :gizzard_attrs, attr)

      {lower(type), lower_values(type, opts)}
    end
  end

  def __slot__(module, name), do: Module.put_attribute(module, :gizzard_slots, name)

  # Attributes belong to the next function, as LiveView's do.
  def __on_definition__(env, _kind, name, _args, _guards, _body) do
    if not String.starts_with?(Atom.to_string(name), "__") do
      Module.delete_attribute(env.module, :gizzard_attrs)
      Module.delete_attribute(env.module, :gizzard_slots)
    end
  end

  defmacro __before_compile__(env) do
    islands = env.module |> Module.get_attribute(:gizzard_islands) |> Enum.reverse()

    # One island by name, for its own template. Public, so that an island that cannot render yet leaves no
    # unused function behind.
    clauses =
      for island <- islands do
        quote do
          @doc false
          def __gizzard__(unquote(island.name)), do: unquote(Macro.escape(island))
        end
      end

    quote do
      @doc false
      def __gizzard__, do: unquote(Macro.escape(islands))
      unquote_splicing(clauses)
    end
  end

  def __solid__(env, name, opts) do
    attrs = take(env.module, :gizzard_attrs)
    slots = take(env.module, :gizzard_slots)

    case Keyword.validate(opts, [:from, ssr: true]) do
      {:ok, opts} ->
        check_island!(env, name, slots)
        island = island(env, name, attrs, opts)
        Module.put_attribute(env.module, :gizzard_islands, island)
        island

      {:error, [option | _]} ->
        error!(env, env.line, "GZ110", """
        solid #{inspect(name)} has an option #{inspect(option)}. It takes from: and ssr:, as in
        solid #{inspect(name)}, from: "shop/Cart.tsx", ssr: false
        """)
    end
  end

  defp take(module, attribute),
    do: module |> Module.delete_attribute(attribute) |> List.wrap() |> Enum.reverse()

  defp check_island!(env, name, slots) do
    case slots do
      [] ->
        :ok

      [slot | _] ->
        error!(env, env.line, "GZ106", """
        solid #{inspect(name)} has a slot #{inspect(slot)}, and slots are delivered in phase 4 of Gizzard.
        Remove the line slot #{inspect(slot)}.
        """)
    end

    if Module.defines?(env.module, {name, 1}) do
      error!(env, env.line, "GZ109", """
      solid #{inspect(name)}: #{name}/1 is already defined in #{inspect(env.module)}.
      Give the island another name.
      """)
    end
  end

  defp island(env, name, attrs, opts) do
    directory = solid_dir(Path.dirname(env.file), File.cwd!())
    file = opts[:from] || Macro.camelize(Atom.to_string(name)) <> ".tsx"
    component = Path.join(directory, file)

    # A module that is recompiled when the component changes, and when a missing one appears.
    Module.put_attribute(env.module, :external_resource, component)

    if not File.regular?(component) do
      IO.warn(
        "gizzard GZ101: solid #{inspect(name)} has no Solid component. Looked for " <>
          "#{Path.relative_to_cwd(component)}.\nCreate it, or name another file: " <>
          "solid #{inspect(name)}, from: \"shop/#{Path.basename(file)}\"",
        env
      )
    end

    %Island{
      name: name,
      module: env.module,
      file: Path.relative_to_cwd(env.file),
      line: env.line,
      solid_dir: Path.relative_to_cwd(directory),
      component: Path.relative_to_cwd(component),
      ssr: opts[:ssr],
      doc: doc(env.module),
      props: Enum.map(attrs, &prop(env, name, &1))
    }
  end

  defp doc(module) do
    case Module.get_attribute(module, :doc) do
      {_line, doc} when is_binary(doc) -> doc
      _ -> nil
    end
  end

  # The nearest `assets/solid` at or above the declaring file, and the project's own if there is none.
  defp solid_dir(directory, root) do
    candidate = Path.join(directory, "assets/solid")

    cond do
      File.dir?(candidate) -> candidate
      directory in [root, Path.dirname(directory)] -> Path.join(root, "assets/solid")
      true -> solid_dir(Path.dirname(directory), root)
    end
  end

  defp prop(env, island, %{name: name, opts: opts, line: line} = attr) do
    check_name!(env, island, name, line)
    check_type!(env, attr)

    %Prop{
      name: name,
      type: env |> with_values(attr) |> nullable(opts),
      key: attr.key,
      line: line,
      doc: if(is_binary(opts[:doc]), do: opts[:doc])
    }
  end

  defp check_name!(env, island, name, line) do
    cond do
      name in @reserved ->
        error!(env, line, "GZ105", """
        attr #{inspect(name)} of solid #{inspect(island)}: solid adds #{inspect(name)} itself.
        Remove the line, or give the prop another name.
        """)

      not Regex.match?(~r/\A[a-z][a-z0-9_]*\z/, Atom.to_string(name)) ->
        error!(env, line, "GZ105", """
        attr #{inspect(name)} of solid #{inspect(island)}: a prop name has lowercase letters, digits and
        underscores only. The browser lowercases attribute names, so the component would receive
        #{name |> Atom.to_string() |> String.downcase()}. Write, for example:

            attr #{inspect(rename(name))}, ...
        """)

      true ->
        :ok
    end
  end

  # A suggestion for the message. It is printed and never turned into an atom that is used.
  defp rename(name) do
    name
    |> Atom.to_string()
    |> Macro.underscore()
    |> String.replace(~r/[^a-z0-9_]/, "_")
    |> String.to_atom()
  end

  defp check_type!(env, %{name: name, type: type, line: line}) do
    case problem(type, []) do
      nil ->
        :ok

      {:live_only, _} ->
        error!(env, line, "GZ102", """
        attr #{inspect(name)} has type #{inspect(type)}, which cannot cross to the browser.
        Write one of #{@types}.
        """)

      {:struct, module, []} ->
        error!(env, line, "GZ103", """
        attr #{inspect(name)} has type #{inspect(type)}, which does not say which fields may be sent to the
        browser. List them:

            attr #{inspect(name)}, #{inspect(name_fields(type, module))}

        Only Ash resources can be used bare, because they mark their public attributes.
        """)

      {:struct, module, path} ->
        error!(env, line, "GZ103", """
        attr #{inspect(name)}: #{Enum.join(path, ".")} holds a #{inspect(module)}, which does not say which
        fields may be sent to the browser. List them inside the list of fields:

            #{nest(path)}
        """)

      {:field, reason} ->
        error!(env, line, "GZ104", "attr #{inspect(name)}: #{reason}\n")

      {:recursive, module} ->
        error!(env, line, "GZ104", """
        attr #{inspect(name)}: #{inspect(module)} holds itself, so it has no finite type. Name its fields:

            attr #{inspect(name)}, {#{inspect(module)}, [:id]}
        """)

      {:unknown, module} ->
        error!(env, line, "GZ102", """
        attr #{inspect(name)} has type #{inspect(type)}, and #{inspect(module)} is not a struct, an Ash
        resource or a Gizzard.Type. Write one of #{@types}.
        """)
    end
  end

  # The first thing in a type that cannot be sent: nil if all of it can. `seen` stops at an embedded resource
  # that holds itself.
  defp problem(type, _seen) when type in @plain or type in @whole_structs, do: nil
  defp problem(type, _seen) when type in @live_only, do: {:live_only, type}
  defp problem({:fun, _} = type, _seen), do: {:live_only, type}
  defp problem({:values, _type, _values}, _seen), do: nil

  defp problem({wrapper, type}, seen) when wrapper in @wrappers or wrapper in [:form, :optional],
    do: problem(type, seen)

  defp problem({:union, members}, seen), do: problem(Map.values(members), seen)

  defp problem(types, seen) when is_list(types),
    do: Enum.find_value(types, &problem(&1, seen))

  defp problem(shape, seen) when is_non_struct_map(shape), do: problem(Map.values(shape), seen)

  defp problem({module, selection}, seen) do
    case Fields.select(module, selection) do
      {:ok, fields} -> Enum.find_value(fields, &field_problem(&1, seen))
      {:error, reason} -> {:field, reason}
    end
  end

  defp problem(module, seen) do
    case Fields.kind(module) do
      :custom ->
        nil

      :resource ->
        if module in seen,
          do: {:recursive, module},
          else: Enum.find_value(Fields.public(module), &field_problem(&1, [module | seen]))

      :struct ->
        {:struct, module, []}

      _ ->
        {:unknown, module}
    end
  end

  defp field_problem({name, type}, seen) do
    case problem(type, seen) do
      {:struct, module, path} -> {:struct, module, [name | path]}
      other -> other
    end
  end

  # The declared type with the bare struct given its fields.
  defp name_fields(module, module), do: {module, [:id, :name]}

  defp name_fields({wrapper, type}, module) when wrapper in @wrappers or wrapper == :form,
    do: {wrapper, name_fields(type, module)}

  defp name_fields(shape, module) when is_non_struct_map(shape),
    do: Map.new(shape, fn {key, type} -> {key, name_fields(type, module)} end)

  defp name_fields(type, _module), do: type

  defp nest([name]), do: "#{name}: [:id, :name]"
  defp nest([name | rest]), do: "#{name}: [#{nest(rest)}]"

  defp with_values(env, %{type: type, opts: opts} = attr) do
    case Keyword.fetch(opts, :values) do
      :error ->
        type

      {:ok, values} ->
        constrain(type, Enum.to_list(values)) ||
          error!(env, attr.line, "GZ108", """
          attr #{inspect(attr.name)} has values:, which applies to :string, :boolean, :integer, :float and
          :atom, not to #{inspect(type)}. Remove values:.
          """)
    end
  end

  defp constrain({:nullable, type}, values) do
    with constrained when constrained != nil <- constrain(type, values),
         do: {:nullable, constrained}
  end

  defp constrain(type, values) when type in @scalars, do: {:values, type, values}
  defp constrain(_type, _values), do: nil

  # An attribute that may be left out, or defaults to nil, is null in the browser when it is.
  defp nullable({:nullable, _} = type, _opts), do: type
  defp nullable(:any, _opts), do: :any

  defp nullable(type, opts) do
    left_out? = !opts[:required] and not Keyword.has_key?(opts, :default)

    if left_out? or Keyword.fetch(opts, :default) == {:ok, nil},
      do: {:nullable, type},
      else: type
  end

  # The first part of a declared type that is not a type, and what to write instead.
  defp unknown(type) when type in @live_only, do: nil
  defp unknown({:fun, arity}) when is_integer(arity), do: nil
  defp unknown(type), do: wrong(type)

  defp wrong(type) when type in @plain, do: nil
  defp wrong({wrapper, type}) when wrapper in @wrappers, do: wrong(type)
  defp wrong({:form, shape}) when is_non_struct_map(shape), do: wrong(shape)
  defp wrong({:form, other}), do: {other, "A form takes a shape: {:form, %{email: :string}}"}

  defp wrong(shape) when is_non_struct_map(shape) do
    Enum.find_value(shape, fn
      {key, type} when is_atom(key) -> wrong(type)
      {key, _type} -> {key, "The keys of a shape are atoms: %{name: :string}"}
    end)
  end

  defp wrong({module, selection}) when is_atom(module) do
    cond do
      not module?(module) ->
        {module, "Write one of #{@types}."}

      not selection?(selection) ->
        {selection,
         "The fields are a list of names: {#{inspect(module)}, [:id, relation: [:name]]}"}

      true ->
        nil
    end
  end

  defp wrong(type) do
    if is_atom(type) and module?(type), do: nil, else: {type, "Write one of #{@types}."}
  end

  defp module?(atom), do: String.starts_with?(Atom.to_string(atom), "Elixir.")

  defp selection?(selection), do: is_list(selection) and Enum.all?(selection, &entry?/1)

  defp entry?({name, nested}), do: is_atom(name) and selection?(nested)
  defp entry?(name), do: is_atom(name)

  # The LiveView type that gives a call site the closest checks. Never a struct for a list of fields: LiveView
  # would not accept a literal of the right shape there.
  defp lower({:list, _}), do: :list
  defp lower({:map, _}), do: :map
  # `note={nil}` must not warn, and LiveView has no type that says "a string or nil".
  defp lower({:nullable, _}), do: :any
  defp lower({:page, _}), do: :map
  defp lower({:async, _}), do: Phoenix.LiveView.AsyncResult
  defp lower({:stream, _}), do: :any
  defp lower({:form, _}), do: Phoenix.HTML.Form
  defp lower(:upload), do: Phoenix.LiveView.UploadConfig
  defp lower({:fun, _} = type), do: type
  defp lower({_module, _selection}), do: :map
  defp lower(shape) when is_non_struct_map(shape), do: :map
  defp lower(type) when type in @plain or type in @live_only, do: type
  defp lower(module), do: if(Fields.kind(module) == :custom, do: :any, else: module)

  # `values:` beside `:any` would reject the nil that the type allows.
  defp lower_values({:nullable, _}, opts) do
    case Keyword.fetch(opts, :values) do
      {:ok, values} -> Keyword.put(opts, :values, Enum.concat(values, [nil]))
      :error -> opts
    end
  end

  defp lower_values(_type, opts), do: opts

  # The stack is the declaring module's line, not Gizzard's internals.
  defp error!(env, line, code, message) do
    error = %CompileError{
      file: Path.relative_to_cwd(env.file),
      line: line,
      description: "gizzard #{code}: " <> String.trim_trailing(message)
    }

    reraise error, Macro.Env.stacktrace(%{env | line: line})
  end
end
