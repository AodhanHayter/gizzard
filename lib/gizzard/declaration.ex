defmodule Gizzard.Declaration do
  @moduledoc false
  # What `attr`, `slot`, `event`, `push` and `solid` do while a declaration module's body runs: keep what is
  # declared for the next island, check it, lower the types of attributes to LiveView's and build the
  # `%Gizzard.Island{}`.

  alias Gizzard.Fields
  alias Gizzard.Island
  alias Gizzard.Island.Event
  alias Gizzard.Island.Prop
  alias Gizzard.Island.Push
  alias Gizzard.Island.Slot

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
  {:nullable, type}, {:page, type}, {:async, type} or {:stream, type}\
  """

  @declared [:gizzard_attrs, :gizzard_slots, :gizzard_events, :gizzard_pushes]

  def __setup__(module) do
    for attribute <- [:gizzard_islands | @declared],
        do: Module.register_attribute(module, attribute, accumulate: true)
  end

  def __attr__(env, name, type, opts) do
    if in_slot = Module.get_attribute(env.module, :gizzard_in_slot) do
      Module.put_attribute(env.module, :gizzard_in_slot, [name | in_slot])
      {type, opts}
    else
      {key, opts} = Keyword.pop(opts, :key, :id)
      check_known!(env, env.line, "attr #{inspect(name)}", type)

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

  def __slot__(env, name, opts, attrs \\ []) do
    slot = %Slot{
      name: name,
      line: env.line,
      required: opts[:required] == true,
      doc: if(is_binary(opts[:doc]), do: opts[:doc])
    }

    Module.put_attribute(env.module, :gizzard_slots, {slot, Enum.reverse(attrs)})
  end

  # Records an event and returns the options of its `on_<name>` attribute.
  def __event__(env, name, payload, opts) do
    check_event_name!(env, name)
    check_once!(env, :gizzard_events, "event", name)

    case Keyword.validate(opts, [:reply, required: true]) do
      {:ok, opts} ->
        check_payload!(env, "event #{inspect(name)}", "event #{inspect(name)},", payload)
        reply = opts[:reply]

        if Keyword.has_key?(opts, :reply) do
          paste = "event #{inspect(name)}, #{inspect(payload)}, reply:"
          check_payload!(env, "the reply of event #{inspect(name)}", paste, reply)
        end

        event = %Event{
          name: name,
          payload: payload,
          reply: reply,
          line: env.line,
          required: opts[:required]
        }

        Module.put_attribute(env.module, :gizzard_events, event)
        [required: opts[:required]]

      {:error, [option | _]} ->
        error!(env, env.line, "GZ110", """
        event #{inspect(name)} has an option #{inspect(option)}. It takes reply: and required:, as in
        event #{inspect(name)}, %{id: :string}, reply: %{ok: :boolean}, required: false
        """)
    end
  end

  def __push__(env, name, payload) do
    if not is_atom(name) do
      error!(env, env.line, "GZ105", """
      push #{inspect(name)}: the name of a push is an atom, as in push :highlight, %{id: :string}
      """)
    end

    check_once!(env, :gizzard_pushes, "push", name)
    check_payload!(env, "push #{inspect(name)}", "push #{inspect(name)},", payload)
    push = %Push{name: name, payload: payload, line: env.line}
    Module.put_attribute(env.module, :gizzard_pushes, push)
  end

  defp check_once!(env, attribute, word, name) do
    if Enum.any?(List.wrap(Module.get_attribute(env.module, attribute)), &(&1.name == name)) do
      error!(env, env.line, "GZ109", """
      #{word} #{inspect(name)} is declared twice for one island. Give one of them another name.
      """)
    end
  end

  # The name is part of a prop name, `on_<name>`, and of an attribute name, `data-e-<name>`.
  defp check_event_name!(env, name) do
    if not (is_atom(name) and lowercase?(name)) do
      error!(env, env.line, "GZ105", """
      event #{inspect(name)}: the name of an event is an atom with lowercase letters, digits and underscores
      only. It is part of an attribute name, which the browser lowercases. Write, for example:

          event :#{rename(name)}, ...
      """)
    end
  end

  # A payload or a reply is a map, and what crosses in it has a type in TypeScript and in JSON.
  defp check_payload!(env, subject, paste, type) do
    if not is_non_struct_map(type) do
      error!(env, env.line, "GZ111", """
      #{subject} has #{inspect(type)} where a shape is expected: a map of field names to types. Write,
      for example:

          #{paste} %{id: :string}
      """)
    end

    check_known!(env, env.line, subject, type)

    with part when part != nil <- client_only(type) do
      error!(env, env.line, "GZ102", """
      #{subject} has type #{inspect(type)}, in which #{inspect(part)} cannot be part of a payload. Forms,
      streams, uploads and JS commands are props of their own: declare each with attr.
      """)
    end

    check_type!(env, env.line, subject, paste, type)
  end

  # The first part of a type that only a whole prop can be.
  defp client_only(type) when type in [:upload, Phoenix.LiveView.JS], do: type
  defp client_only({wrapper, _} = type) when wrapper in [:stream, :form, :write_only], do: type
  defp client_only({wrapper, type}) when wrapper in @wrappers, do: client_only(type)

  defp client_only(shape) when is_non_struct_map(shape),
    do: shape |> Map.values() |> Enum.find_value(&client_only/1)

  defp client_only(_type), do: nil

  # What is declared belongs to the next function, as LiveView's attributes do.
  def __on_definition__(env, _kind, name, _args, _guards, _body) do
    if not String.starts_with?(Atom.to_string(name), "__") do
      Enum.each(@declared, &Module.delete_attribute(env.module, &1))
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
    events = take(env.module, :gizzard_events)
    pushes = take(env.module, :gizzard_pushes)

    case Keyword.validate(opts, [:from, ssr: true]) do
      {:ok, opts} ->
        check_island!(env, name)
        slots = Enum.map(slots, &check_slot!(env, name, &1))
        check_children!(env, name, attrs, slots)
        check_one_form!(env, name, attrs)
        island = %{island(env, name, attrs, opts) | events: events, pushes: pushes, slots: slots}
        check_functions!(env, island)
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

  # A slot arrives as an element that the component places, so there is nothing to pass it attributes or `:let`.
  defp check_slot!(env, island, {slot, [_ | _] = attrs}) do
    names = Enum.map_join(attrs, ", ", &inspect/1)

    error!(env, slot.line, "GZ106", """
    slot #{inspect(slot.name)} of solid #{inspect(island)} declares attributes (#{names}). A slot of an island takes no
    attributes and no :let: the component receives its content as one element. Declare it with:

        slot #{inspect(slot.name)}

    and pass what differs as a prop, with attr.
    """)
  end

  defp check_slot!(env, island, {slot, []}) do
    if not lowercase?(slot.name) do
      error!(env, slot.line, "GZ105", """
      slot #{inspect(slot.name)} of solid #{inspect(island)}: a slot name has lowercase letters, digits and underscores
      only. It is part of an attribute name, which the browser lowercases. Write, for example:

          slot :#{rename(slot.name)}
      """)
    end

    slot
  end

  # The default slot arrives as `props.children`.
  defp check_children!(env, island, attrs, slots) do
    taken = Enum.map(attrs, &{"attr", &1.name, &1.line})
    taken = taken ++ Enum.map(slots, &{"slot", &1.name, &1.line})

    with %Slot{} <- Enum.find(slots, &(&1.name == :inner_block)),
         {kind, :children, line} <- Enum.find(taken, &match?({_, :children, _}, &1)) do
      error!(env, line, "GZ105", """
      #{kind} :children of solid #{inspect(island)}: the slot :inner_block arrives as children too. Give this one
      another name.
      """)
    end
  end

  defp check_island!(env, name) do
    if Module.defines?(env.module, {name, 1}) do
      error!(env, env.line, "GZ109", """
      solid #{inspect(name)}: #{name}/1 is already defined in #{inspect(env.module)}.
      Give the island another name.
      """)
    end
  end

  # A function of the same name would take the generated clauses among its own, and could answer before them.
  defp check_functions!(env, island) do
    generated =
      [push: {4, island.pushes}, reply: {3, Enum.filter(island.events, & &1.reply)}]
      |> Enum.filter(fn {_kind, {_arity, declared}} -> declared != [] end)
      |> Enum.map(fn {kind, {arity, _declared}} -> {:"#{kind}_#{island.name}", arity} end)

    case Enum.find(generated, &Module.defines?(env.module, &1)) do
      nil ->
        :ok

      {function, arity} ->
        error!(env, env.line, "GZ109", """
        solid #{inspect(island.name)} defines #{function}/#{arity}, which is already defined in
        #{inspect(env.module)}. Give your function another name.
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

  defp prop(env, island, %{name: name, type: type, opts: opts, line: line} = attr) do
    check_name!(env, island, name, line)
    check_form!(env, attr)
    check_type!(env, line, "attr #{inspect(name)}", "attr #{inspect(name)},", type)
    check_commands!(env, attr)
    check_stream!(env, attr)

    %Prop{
      name: name,
      type: env |> with_values(attr) |> nullable(opts),
      key: attr.key,
      line: line,
      doc: if(is_binary(opts[:doc]), do: opts[:doc])
    }
  end

  defp lowercase?(name), do: Regex.match?(~r/\A[a-z][a-z0-9_]*\z/, Atom.to_string(name))

  defp check_name!(env, island, name, line) do
    cond do
      name in @reserved ->
        error!(env, line, "GZ105", """
        attr #{inspect(name)} of solid #{inspect(island)}: solid adds #{inspect(name)} itself.
        Remove the line, or give the prop another name.
        """)

      not lowercase?(name) ->
        error!(env, line, "GZ105", """
        attr #{inspect(name)} of solid #{inspect(island)}: a prop name has lowercase letters, digits and
        underscores only. The browser lowercases attribute names, so the component would receive
        #{name |> Atom.to_string() |> String.downcase()}. Write, for example:

            attr :#{rename(name)}, ...
        """)

      true ->
        :ok
    end
  end

  defp rename(name) do
    name |> to_string() |> Macro.underscore() |> String.replace(~r/[^a-z0-9_]/, "_")
  end

  # `subject` names the declaration in a message, and `paste` starts the line that declares the type.
  defp check_type!(env, line, subject, paste, type) do
    case problem(type, []) do
      nil ->
        :ok

      {:live_only, _} ->
        error!(env, line, "GZ102", """
        #{subject} has type #{inspect(type)}, which cannot cross to the browser.
        Write one of #{@types}.
        """)

      {:struct, module, []} ->
        error!(env, line, "GZ103", """
        #{subject} has type #{inspect(type)}, which does not say which fields may be sent to the
        browser. List them:

            #{paste} #{inspect(name_fields(type, module))}

        Only Ash resources can be used bare, because they mark their public attributes.
        """)

      {:struct, module, path} ->
        error!(env, line, "GZ103", """
        #{subject}: #{Enum.join(path, ".")} holds a #{inspect(module)}, which does not say which
        fields may be sent to the browser. List them inside the list of fields:

            #{nest(path)}
        """)

      {:field, reason} ->
        error!(env, line, "GZ104", "#{subject}: #{reason}\n")

      {:recursive, module} ->
        error!(env, line, "GZ104", """
        #{subject}: #{inspect(module)} holds itself, so it has no finite type. Name its fields:

            #{paste} {#{inspect(module)}, [:id]}
        """)

      {:unknown, module} ->
        error!(env, line, "GZ102", """
        #{subject} has type #{inspect(type)}, and #{inspect(module)} is not a struct, an Ash
        resource or a Gizzard.Type. Write one of #{@types}.
        """)
    end
  end

  # One `<form>` stands beside an island, and the controls of its one form join it.
  defp check_one_form!(env, island, attrs) do
    with [_first, %{name: name, line: line} | _] <-
           Enum.filter(attrs, &match?(%{type: {:form, _}}, &1)) do
      error!(env, line, "GZ112", """
      attr #{inspect(name)} of solid #{inspect(island)} is a second form. An island has one form. Declare the fields
      of both in one shape, or make an island of each.
      """)
    end
  end

  # A form is a whole prop with a shape of its own, and always there. So is an upload.
  defp check_form!(env, %{name: name, type: {:form, shape}, line: line} = attr) do
    check_required!(env, attr, "a form")
    check_fields!(env, name, line, shape, [])
  end

  defp check_form!(env, %{type: :upload} = attr), do: check_required!(env, attr, "an upload")

  defp check_form!(env, %{name: name, type: type, line: line}) do
    if part = form_part(type) do
      error!(env, line, "GZ112", """
      attr #{inspect(name)} has type #{inspect(type)}, in which #{inspect(part)} cannot be. A form is a prop of
      its own, and {:write_only, type} is a field of one. Write, for example:

          attr #{inspect(name)}, {:form, %{password: {:write_only, :string}}}, required: true
      """)
    end
  end

  defp check_required!(env, %{name: name, type: type, opts: opts, line: line}, what) do
    if opts[:required] != true do
      error!(env, line, "GZ112", """
      attr #{inspect(name)} is #{what}, which is never left out. Declare it with:

          attr #{inspect(name)}, #{inspect(type)}, required: true
      """)
    end
  end

  defp check_fields!(env, attr, line, shape, path) do
    Enum.each(shape, fn {field, type} ->
      path = path ++ [field]

      case Gizzard.Wire.Form.field_kind(type) do
        {kind, nested} when kind in [:one, :many] ->
          check_fields!(env, attr, line, nested, path)

        :invalid ->
          error!(env, line, "GZ112", """
          attr #{inspect(attr)}: the field #{Enum.join(path, ".")} of the form has type #{inspect(type)}.
          A field of a form is one of:

            :string, :boolean, :integer, :float, :atom, Date, Time, DateTime, NaiveDateTime,
            Decimal, URI, a Gizzard.Type, or {:list, type} of one of these, for a control
            {:write_only, type}, for a control whose value is submitted and never sent back
            %{field: type}, for a nested form, and {:list, %{field: type}} for a list of them
          """)

        _leaf ->
          :ok
      end
    end)
  end

  # The first part of a type that only a form, a field of one or an upload can be.
  defp form_part(:upload), do: :upload
  defp form_part({wrapper, _} = type) when wrapper in [:form, :write_only], do: type
  # A stream's rows are checked by `check_stream!/2`, which says what a row is.
  defp form_part({wrapper, type}) when wrapper in @wrappers and wrapper != :stream,
    do: form_part(type)

  defp form_part(shape) when is_non_struct_map(shape),
    do: shape |> Map.values() |> Enum.find_value(&form_part/1)

  defp form_part(_type), do: nil

  # A JS command becomes a function, so it is a whole prop and not a value inside one.
  defp check_commands!(_env, %{type: Phoenix.LiveView.JS}), do: :ok
  defp check_commands!(_env, %{type: {:nullable, Phoenix.LiveView.JS}}), do: :ok

  defp check_commands!(env, %{name: name, type: type, line: line}) do
    if holds_commands?(type) do
      error!(env, line, "GZ102", """
      attr #{inspect(name)} has type #{inspect(type)}, which holds a JS command inside a value. A command
      becomes a function in the browser, so it is a prop of its own. Declare it with:

          attr :#{name}_command, Phoenix.LiveView.JS
      """)
    end
  end

  defp holds_commands?(Phoenix.LiveView.JS), do: true
  defp holds_commands?({wrapper, type}) when wrapper in @wrappers, do: holds_commands?(type)
  defp holds_commands?({:form, shape}), do: holds_commands?(shape)

  defp holds_commands?(shape) when is_non_struct_map(shape),
    do: shape |> Map.values() |> Enum.any?(&holds_commands?/1)

  defp holds_commands?(_type), do: false

  # A stream is a whole prop, and each of its rows an object, which carries the row's DOM id to the component.
  defp check_stream!(env, %{name: name, type: {:stream, row}, line: line}) do
    if not row?(row) do
      error!(env, line, "GZ102", """
      attr #{inspect(name)} has type #{inspect({:stream, row})}, whose rows are not objects with known fields.
      A component identifies a row by the __dom_id that it adds to it. Write, for example:

          attr #{inspect(name)}, {:stream, %{id: :string, text: :string}}
      """)
    end

    with part when part != nil <- client_only(row) do
      error!(env, line, "GZ102", """
      attr #{inspect(name)} has type #{inspect({:stream, row})}, in which #{inspect(part)} cannot be part of a row.
      Forms, streams, uploads and JS commands are props of their own: declare each with attr.
      """)
    end
  end

  defp check_stream!(env, %{name: name, type: type, line: line}) do
    with {:stream, _row} = stream <- client_stream(type) do
      error!(env, line, "GZ102", """
      attr #{inspect(name)} has type #{inspect(type)}, which holds a stream inside a value. A stream is a prop
      of its own, and is empty rather than nil. Declare it with:

          attr #{inspect(name)}, #{inspect(stream)}
      """)
    end
  end

  defp row?(:map), do: true
  defp row?(shape) when is_non_struct_map(shape), do: true
  defp row?({wrapper, _}) when wrapper in @wrappers or wrapper in [:form, :fun], do: false
  defp row?({_module, _selection}), do: true
  defp row?(module), do: Fields.kind(module) == :resource

  defp client_stream({:stream, _} = type), do: type
  defp client_stream({wrapper, type}) when wrapper in @wrappers, do: client_stream(type)
  defp client_stream({:form, shape}), do: client_stream(shape)

  defp client_stream(shape) when is_non_struct_map(shape),
    do: shape |> Map.values() |> Enum.find_value(&client_stream/1)

  defp client_stream(_type), do: nil

  # The first thing in a type that cannot be sent: nil if all of it can. `seen` stops at an embedded resource
  # that holds itself.
  defp problem(type, _seen) when type in @plain or type in @whole_structs, do: nil
  defp problem(type, _seen) when type in @live_only, do: {:live_only, type}
  defp problem({:fun, _} = type, _seen), do: {:live_only, type}
  defp problem({:values, _type, _values}, _seen), do: nil
  defp problem({:write_only, type}, seen), do: problem(type, seen)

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
  # A stream that is left out has no rows.
  defp nullable({:stream, _} = type, _opts), do: type

  defp nullable(type, opts) do
    left_out? = !opts[:required] and not Keyword.has_key?(opts, :default)

    if left_out? or Keyword.fetch(opts, :default) == {:ok, nil},
      do: {:nullable, type},
      else: type
  end

  defp check_known!(env, line, subject, type) do
    with {part, advice} <- unknown(type) do
      error!(env, line, "GZ102", """
      #{subject} has type #{inspect(type)}, in which #{inspect(part)} is not a type.

      #{advice}
      """)
    end
  end

  # The first part of a declared type that is not a type, and what to write instead.
  defp unknown(type) when type in @live_only, do: nil
  defp unknown({:fun, arity}) when is_integer(arity), do: nil
  defp unknown(type), do: wrong(type)

  defp wrong(type) when type in @plain, do: nil
  defp wrong({wrapper, type}) when wrapper in @wrappers or wrapper == :write_only, do: wrong(type)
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
    values = opts[:values]

    # What cannot be enumerated is left for LiveView to refuse.
    if Enumerable.impl_for(values),
      do: Keyword.put(opts, :values, Enum.concat(values, [nil])),
      else: opts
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
