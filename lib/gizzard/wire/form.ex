defmodule Gizzard.Wire.Form do
  @moduledoc false
  # A `%Phoenix.HTML.Form{}` as a `{:form, shape}` prop: one walk that the shape drives, over the public
  # `Phoenix.HTML.FormData` protocol. So a map, an Ecto changeset and an `AshPhoenix.Form` are read the same way,
  # and only declared fields are read. `form.data`, `form.source` and `form.options` are looked into for two things
  # alone, and no value of theirs is sent or printed: which struct the data is, and whether a declared field of an
  # AshPhoenix form's record holds one of Ash's two markers in place of its value (`withheld/2`).

  alias Gizzard.EncodeError
  alias Gizzard.Fields
  alias Gizzard.Wire

  @leaves [:string, :boolean, :integer, :float, :atom] ++
            [Date, Time, DateTime, NaiveDateTime, Decimal, URI]

  # The hidden inputs that a form source needs, beside the primary keys of nested forms.
  @structural [:_persistent_id, :_form_type, :_touched, :_index, :_union_type]

  # Phoenix's name for the marker that keeps a row's identity across a reorder.
  @persistent_id "_persistent_id"

  @doc """
  What a field of a form's shape is: a leaf that a control holds, a leaf that is submitted and never sent back,
  one nested form, or a list of them.
  """
  @spec field_kind(term) :: :leaf | :write_only | {:one, map} | {:many, map} | :invalid
  def field_kind({:write_only, type}),
    do: if(field_kind(type) == :leaf, do: :write_only, else: :invalid)

  def field_kind({:nullable, type}), do: field_kind(type)

  def field_kind({:list, type}) do
    case field_kind(type) do
      {:one, shape} -> {:many, shape}
      :leaf -> if(list?(type), do: :invalid, else: :leaf)
      _ -> :invalid
    end
  end

  def field_kind(shape) when is_non_struct_map(shape), do: {:one, shape}
  def field_kind({:values, _type, _values}), do: :leaf
  def field_kind(type) when type in @leaves, do: :leaf

  def field_kind(module) when is_atom(module),
    do: if(custom?(module), do: :leaf, else: :invalid)

  def field_kind(_type), do: :invalid

  defp list?({:list, _}), do: true
  defp list?({:nullable, type}), do: list?(type)
  defp list?(_type), do: false

  defp custom?(module),
    do: String.starts_with?(Atom.to_string(module), "Elixir.") and Fields.kind(module) == :custom

  @doc "The plain form of `form` for its declared shape. `at` is the path, innermost segment first."
  @spec encode(Phoenix.HTML.Form.t(), map, Wire.path()) :: map
  def encode(%Phoenix.HTML.Form{} = form, shape, at) do
    # The record that the form is for keeps its primary key on the server, as with `<.form>`.
    {node, valid?} = node(form, shape, at, @structural, form.id)
    Map.put(node, "valid", valid?)
  end

  # One form, and whether it and every nested form under it is without errors. `hidden` names the hidden fields
  # that are sent, and `owner` says what the form is in.
  defp node(form, shape, at, hidden, owner) do
    start =
      {%{
         "id" => form.id || "",
         "key" => key(form, owner),
         "name" => form.name || "",
         "hidden" => hidden(form, hidden, at),
         "fields" => %{},
         "forms" => %{},
         "lists" => %{}
       }, form.errors == []}

    Enum.reduce(shape, start, fn {name, type}, {node, valid?} ->
      kind = field_kind(type)

      {node, part_valid?} =
        if withheld(form, name) == :forbidden,
          do: {put_unavailable(node, kind, form, {name, type}, [name | at]), true},
          else: add(node, kind, form, {name, type}, [name | at])

      {node, valid? and part_valid?}
    end)
  end

  # A field that the actor may not see, whatever the params have for it. A control that showed it as empty would
  # overwrite it. A nested form and a list are left out as a whole, with the hidden inputs that would submit them.
  defp put_unavailable(node, {:one, _shape}, _form, {name, _type}, _at),
    do: put_in(node, ["forms", Atom.to_string(name)], nil)

  defp put_unavailable(node, {:many, _shape}, _form, {name, _type}, _at),
    do: put_in(node, ["lists", Atom.to_string(name)], nil)

  defp put_unavailable(node, _leaf, form, {name, type}, at) do
    # As a write-only field, whose value is not read.
    field = form |> field(name, type, true, at) |> Map.take(["id", "name", "errors"])
    put_in(node, ["fields", Atom.to_string(name)], Map.put(field, "unavailable", true))
  end

  # One field of the shape into the node of its form, and whether what it nests is without errors.
  defp add(node, {:one, shape}, form, {name, _type}, at) do
    {child, valid?} = one(form, name, shape, at, [node["key"], name])
    {put_in(node, ["forms", Atom.to_string(name)], child), valid?}
  end

  defp add(node, {:many, shape}, form, {name, _type}, at) do
    {list, valid?} = many(form, name, shape, at, [node["key"], name])
    node = put_in(node, ["lists", Atom.to_string(name)], list)

    # Without a drop param, Ecto takes a list with no rows as not sent, and keeps what the data had.
    if list["rows"] == [] and not ash?(form),
      do: {Map.update!(node, "hidden", &(&1 ++ [[list["drop"], ""]])), valid?},
      else: {node, valid?}
  end

  defp add(node, kind, form, {name, type}, at) do
    # Without its value, the control would show an empty one and submit that. A write-only field shows none anyway,
    # and params are a value of the form's own, such as the ids that an argument takes.
    if kind == :leaf and withheld(form, name) == :not_loaded and param(form, name) == nil,
      do: fail!(at, missing: {:load, name})

    field = field(form, name, type, kind == :write_only, at)
    {put_in(node, ["fields", Atom.to_string(name)], field), true}
  end

  defp field(form, name, type, write_only?, at) do
    field = form[name]
    {type, list?} = unwrap(type)
    errors = errors(field, form.errors, write_only?, at)

    node = %{
      "id" => field.id,
      "name" => if(list?, do: field.name <> "[]", else: field.name),
      "value" =>
        if(write_only?, do: empty(type, list?), else: value(field.value, type, list?, at)),
      "errors" => errors
    }

    # Whether the form still has what the user typed, which is all that is said of it.
    if write_only?,
      do: Map.merge(node, %{"writeOnly" => true, "held" => param(form, name) not in [nil, ""]}),
      else: node
  end

  defp param(form, name), do: (form.params || %{})[Atom.to_string(name)]

  defp unwrap({wrapper, type}) when wrapper in [:nullable, :write_only], do: unwrap(type)
  defp unwrap({:list, type}), do: {elem(unwrap(type), 0), true}
  defp unwrap(type), do: {type, false}

  defp empty(_type, true), do: []
  defp empty(:boolean, false), do: false
  defp empty(_type, false), do: ""

  # What the control holds: a text, a list of texts for a control that takes several, or whether a box is ticked.
  defp value(value, :boolean, false, _at), do: value in [true, "true"]
  defp value(values, type, true, at) when is_list(values), do: texts(values, type, at)
  defp value(value, _type, true, _at) when value in [nil, ""], do: []
  defp value(value, type, true, at), do: texts([value], type, at)
  defp value(value, type, false, at), do: text(value, type, at)

  # The empty text is what the hidden input of a control with nothing chosen sends.
  defp texts(values, type, at) do
    for {value, index} <- Enum.with_index(values), value not in [nil, ""] do
      text(value, type, [index | at])
    end
  end

  defp text(nil, _type, _at), do: ""
  defp text(value, _type, at) when is_binary(value), do: Wire.to_plain!(value, :string, path(at))
  defp text(value, _type, _at) when is_atom(value) or is_integer(value), do: to_string(value)
  defp text(value, _type, _at) when is_float(value), do: to_string(value)
  defp text(%Date{} = value, _type, _at), do: Date.to_iso8601(value)
  defp text(%Time{} = value, _type, _at), do: Time.to_iso8601(value)

  # As `<.input type="datetime-local">` writes them.
  defp text(%module{} = value, _type, _at) when module in [DateTime, NaiveDateTime],
    do: Phoenix.HTML.Form.normalize_value("datetime-local", value)

  defp text(%{__struct__: Decimal} = value, _type, at),
    do: Wire.to_plain!(value, Decimal, path(at))

  defp text(%{__struct__: module} = value, _type, at)
       when module in [
              Ash.CiString,
              Ash.NotLoaded,
              Ash.ForbiddenField,
              Ecto.Association.NotLoaded
            ] do
    case Wire.to_plain!(value, {:nullable, :string}, path(at)) do
      nil -> ""
      text -> text
    end
  end

  # A custom type of the application's own gives the text of its values. A list of its texts is not one.
  defp text(value, type, at) do
    if is_atom(type) and type not in @leaves and custom?(type),
      do: value |> Wire.to_plain!(type, path(at)) |> text(:string, at),
      else: fail!(at, expected: type, got: Wire.describe(value))
  end

  # Errors are shown only for inputs that the user has used, as `<.input>` does. `secret?`: the value may not be sent,
  # and an error may carry it.
  defp errors(field, errors, secret?, at) do
    if Phoenix.Component.used_input?(field) do
      for {name, error} <- errors, name == field.field, do: translate(error, secret?, at)
    else
      []
    end
  end

  defp translate({message, opts}, secret?, at) do
    opts = if secret?, do: Keyword.delete(opts, :value), else: opts

    case translated(message, opts, at) do
      text when is_binary(text) ->
        text

      other ->
        fail!(at,
          expected: "a string from the function that config :gizzard, :translate_error names",
          got: Wire.describe(other)
        )
    end
  end

  defp translate(_error, _secret?, at) do
    fail!(at,
      expected: "an error of the form {message, options}",
      got: "an error of another shape"
    )
  end

  # An exception here may print the error's variables, which can hold anything, so only its name is kept.
  defp translated(message, opts, at) do
    case Application.get_env(:gizzard, :translate_error) do
      nil -> interpolate(message, opts)
      {module, function} -> apply(module, function, [{message, opts}])
    end
  rescue
    exception ->
      fail!(at,
        expected:
          "config :gizzard, :translate_error to name a {module, function} of one argument",
        got: "an error that could not be translated: #{inspect(exception.__struct__)}"
      )
  end

  defp interpolate(message, opts) do
    Enum.reduce(opts, message, fn {key, value}, text ->
      String.replace(text, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end

  # The record that a form is for, so that the browser can tell when the form becomes one for another: a digest of
  # its struct and primary key. Without a primary key it is the form's place. A digest of a small integer alone
  # would tell it to whoever tries them all, so it takes a secret.
  defp key(form, owner) do
    ids = for name <- primary_key(form), id = form.hidden[name], do: {name, id}
    record = {owner, module(form), if(ids == [], do: form.id, else: ids)}
    text = "gizzard form" <> :erlang.term_to_binary(record, [:deterministic])

    :hmac
    |> :crypto.mac(:sha256, secret(), text)
    |> binary_part(0, 9)
    |> Base.url_encode64()
  end

  defp module(%{data: %module{}}), do: module
  defp module(_form), do: nil

  # Ecto and AshPhoenix put it in a hidden field, beside what an application may have added.
  defp primary_key(form) do
    module = module(form)

    if module != nil and Code.ensure_loaded?(module) and
         function_exported?(module, :__schema__, 1),
       do: module.__schema__(:primary_key),
       else: []
  end

  # The endpoint's secret, so that the server render, the join and a rejoin to another machine agree. LiveView and
  # `protect_from_forgery` give it to `Plug.CSRFProtection`, which keeps it here. Without them, a secret of this
  # VM's: a rejoin elsewhere then drops what was typed and not sent.
  defp secret do
    case Process.get(:plug_csrf_token_per_host) do
      %{secret_key_base: secret} when is_binary(secret) -> secret
      _ -> Gizzard.Application.secret()
    end
  end

  # An application can add hidden fields of its own, which are not sent.
  defp hidden(form, names, at) do
    for {key, value} <- form.hidden,
        key in names,
        item <- List.wrap(value),
        item not in [nil, false] do
      name = Phoenix.HTML.Form.input_name(form, key)
      name = if is_list(value), do: name <> "[]", else: name
      [name, text(item, :string, [key | at])]
    end
  end

  defp one(form, name, shape, at, owner) do
    case nested(form, name, %{}, at) do
      [] -> {nil, errors_of(form, name) == []}
      [child] -> node(child, shape, at, @structural ++ primary_key(child), owner)
    end
  end

  defp many(form, name, shape, at, owner) do
    {rows, valid?} =
      form
      |> nested(name, [], at)
      |> persistent(form, name)
      |> Enum.with_index()
      |> Enum.map_reduce(errors_of(form, name) == [], fn {row, index}, valid? ->
        names = @structural ++ primary_key(row)
        {node, row_valid?} = node(row, shape, [index | at], names, owner)
        {node, valid? and row_valid?}
      end)

    # A list's own errors, such as one about its length. Whether it was used is read from the params alone.
    field = %Phoenix.HTML.FormField{
      form: form,
      field: name,
      id: "",
      name: "",
      errors: [],
      value: nil
    }

    list =
      Map.merge(operations(form, name), %{
        "errors" => errors(field, form.errors, false, at),
        "rows" => rows
      })

    {list, valid?}
  end

  defp errors_of(form, name), do: for({^name, error} <- form.errors, do: error)

  defp nested(form, name, default, at) do
    forms = forms(form, name, default, at)
    relationship = if forms == [] and ash?(form), do: not_loaded(form, name)
    if relationship, do: fail!(at, missing: {:load, relationship}), else: forms
  end

  # The relationship that a nested form of AshPhoenix shows, if it was not loaded. AshPhoenix gives no forms for it
  # and does not say why, and a submit of that empty list can delete every record that it did not show. A nested form
  # without `:data` is one that only adds.
  defp not_loaded(form, name) do
    shows? = Keyword.has_key?(form.source.form_keys[name] || [], :data)

    if shows? and param(form, name) == nil and withheld(form, name) == :not_loaded,
      do: stored_as(form, name)
  end

  # Why the record of an AshPhoenix form has no value for a declared field: the actor may not see it, or it was not
  # read. AshPhoenix shows both as empty. Only which of Ash's two markers it is is read, and nothing inside it: one
  # can hold the value. A form that creates a record has no stored value to lose. Ecto leaves no such sign.
  defp withheld(%{source: %{type: type}} = form, name) when type != :create do
    if ash?(form), do: marker(form.data, stored_as(form, name))
  end

  defp withheld(_form, _name), do: nil

  # AshPhoenix wraps the member of a union.
  defp marker(%{__struct__: wrapper, value: value}, field)
       when wrapper in [Ash.Union, AshPhoenix.Form.WrappedValue],
       do: marker(value, field)

  defp marker(data, field) do
    case data do
      %{^field => %{__struct__: Ash.ForbiddenField}} -> :forbidden
      %{^field => %{__struct__: Ash.NotLoaded}} -> :not_loaded
      _ -> nil
    end
  end

  # A nested form can have another name than the relationship that it manages.
  defp stored_as(form, name) do
    case (form.source.form_keys[name] || [])[:managed_relationship] do
      {_source, relationship, _opts} -> relationship
      _ -> name
    end
  end

  defp forms(form, name, default, at) do
    if form.impl == Phoenix.HTML.FormData.Map do
      # A row that came from params has no data, and reading a field that its params lack would raise.
      for row <- form.impl.to_form(form.source, form, name, default: default),
          do: %{row | data: row.data || %{}}
    else
      form.impl.to_form(form.source, form, name, [])
    end
  rescue
    exception ->
      case unloaded(form, name) do
        nil ->
          fail!(at,
            expected: "nested forms",
            got: "#{inspect(exception.__struct__)} from the form's source",
            hint:
              "For an Ecto changeset, the field must be an association that the query preloads, or an embed. " <>
                "For an AshPhoenix form, load a relationship and configure the nested form: " <>
                "AshPhoenix.Form.for_update(record, :update, forms: [auto?: true])."
          )

        how ->
          fail!(at, missing: {how, name})
      end
  end

  # Whether the field is one that was not read. Asked only when the source refused it, because a new record's
  # associations are not loaded either, and are empty.
  defp unloaded(form, name) do
    case Phoenix.HTML.Form.input_value(form, name) do
      %{__struct__: Ecto.Association.NotLoaded} -> :preload
      %{__struct__: Ash.NotLoaded} -> :load
      _ -> nil
    end
  rescue
    _ -> nil
  end

  # The identity of each row, as `inputs_for` keeps it: sent back in a hidden input, so that a row keeps its DOM
  # id when the server moves it.
  defp persistent(forms, parent, name) do
    seen =
      for %{params: %{@persistent_id => id}} <- forms, is_binary(id), into: MapSet.new(), do: id

    {forms, _} =
      Enum.map_reduce(forms, seen, fn form, seen ->
        {id, seen} =
          case form.params do
            %{@persistent_id => id} when is_binary(id) -> {id, seen}
            _ -> next_id(MapSet.size(seen), seen)
          end

        form = %{
          form
          | id: "#{parent.id}_#{name}_#{id}",
            params: Map.put(form.params, @persistent_id, id),
            hidden: [{:_persistent_id, id} | form.hidden]
        }

        {form, seen}
      end)

    forms
  end

  defp next_id(number, seen) do
    id = Integer.to_string(number)

    if MapSet.member?(seen, id),
      do: next_id(number + 1, seen),
      else: {id, MapSet.put(seen, id)}
  end

  # The names of the params that add, remove and reorder rows: the ones that `cast_assoc/3` documents for
  # `sort_param` and `drop_param`, and the ones that AshPhoenix reads. They differ in what `sort` holds.
  defp operations(form, name) do
    param = &Phoenix.HTML.Form.input_name(form, &1)

    if ash?(form) do
      %{
        "name" => param.(name),
        "sort" => param.("_sort_#{name}") <> "[]",
        "drop" => param.("_drop_#{name}") <> "[]",
        "add" => [param.("_add_#{name}"), "end"],
        "order" => "positions"
      }
    else
      sort = param.("#{name}_sort") <> "[]"

      %{
        "name" => param.(name),
        "sort" => sort,
        "drop" => param.("#{name}_drop") <> "[]",
        "add" => [sort, "new"],
        "order" => "sequence"
      }
    end
  end

  defp ash?(form), do: form.impl == Phoenix.HTML.FormData.AshPhoenix.Form

  defp path(at), do: Enum.reverse(at)

  defp fail!(at, fields), do: raise(struct!(EncodeError, [at: path(at)] ++ fields))
end
