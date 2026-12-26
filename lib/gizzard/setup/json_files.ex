defmodule Gizzard.Setup.JsonFiles do
  @moduledoc false
  # `assets/package.json` and `assets/tsconfig.json`, merged as data with their keys kept in order. An object is
  # `{:object, [{key, value}]}`, which `JSON` decodes to and `:json.format` writes.

  @type object :: {:object, [{String.t(), term()}]}
  @type result :: {:ok, String.t()} | {:manual, reason :: String.t(), lines :: [String.t()]}

  @doc "The content as data, with the keys of each object in the order of the file."
  @spec decode(String.t()) :: {:ok, term()} | :error
  def decode(content) do
    decoders = [
      object_start: fn _ -> [] end,
      object_push: fn key, value, pairs -> [{key, value} | pairs] end,
      object_finish: fn pairs, outer -> {{:object, Enum.reverse(pairs)}, outer} end
    ]

    case JSON.decode(content, nil, decoders) do
      {value, _, rest} -> if String.trim(rest) == "", do: {:ok, value}, else: :error
      {:error, _} -> :error
    end
  end

  defp encode(value) do
    formatter = fn
      nil, _, _ -> "null"
      {:object, pairs}, format, state -> :json.format_key_value_list(pairs, format, state)
      other, format, state -> :json.format_value(other, format, state)
    end

    IO.iodata_to_binary(:json.format(value, formatter))
  end

  @doc "The value of `key` in an object, or `nil`."
  @spec get(object() | term(), String.t()) :: term()
  def get({:object, pairs}, key) do
    case List.keyfind(pairs, key, 0) do
      {_, value} -> value
      nil -> nil
    end
  end

  def get(_, _), do: nil

  defp put({:object, pairs}, key, value) do
    if List.keymember?(pairs, key, 0),
      do: {:object, List.keyreplace(pairs, key, 0, {key, value})},
      else: {:object, pairs ++ [{key, value}]}
  end

  @doc """
  Adds what `package.json` lacks for Gizzard, and raises a version that is too old for it, such as the Vite 6 that
  `phoenix_vite` asks for. `gizzard` is the path of the package from `assets/`.
  """
  @spec package(String.t(), String.t()) :: result()
  def package(content, gizzard) do
    wanted = [
      {"dependencies", "gizzard", "file:#{gizzard}", nil},
      {"dependencies", "solid-js", "^2.0.6", 2},
      {"dependencies", "@solidjs/web", "^2.0.6", 2},
      {"devDependencies", "@solidjs/vite-plugin", "^3.0.1", 3},
      {"devDependencies", "typescript", "^7.1.2", nil},
      {"devDependencies", "vite", "^8.4.6", 8}
    ]

    with {:ok, {:object, _} = package} <- decode(content),
         [] <- solid_one(package) do
      {:ok, rewrite(content, package, Enum.reduce(wanted, package, &require_package/2))}
    else
      [_ | _] = found ->
        {:manual,
         "it asks for #{Enum.join(found, " and ")}, and Gizzard needs Solid 2. Another library of yours may need " <>
           "Solid 1, and one application cannot bundle both", lines(wanted)}

      _ ->
        {:manual, "it is not a JSON object", lines(wanted)}
    end
  end

  defp lines(wanted),
    do: Enum.map(wanted, fn {section, name, spec, _} -> ~s|#{section}: "#{name}": "#{spec}"| end)

  defp solid_one(package) do
    for name <- ["solid-js", "@solidjs/web"],
        spec = spec(package, name),
        major(spec) == 1,
        do: ~s|"#{name}": "#{spec}"|
  end

  @doc "The version that `package.json` asks for, in either section."
  @spec spec(object(), String.t()) :: String.t() | nil
  def spec(package, name) do
    get(get(package, "dependencies"), name) || get(get(package, "devDependencies"), name)
  end

  @doc "Each package whose major version is higher in `now` than in `before`, with both."
  @spec raised(String.t(), String.t()) :: [String.t()]
  def raised(before, now) do
    with {:ok, before} <- decode(before), {:ok, now} <- decode(now) do
      for section <- ["dependencies", "devDependencies"],
          {:object, pairs} <- [get(before, section)],
          {name, old} <- pairs,
          new = spec(now, name),
          is_integer(major(old)) and is_integer(major(new)) and major(old) < major(new),
          do: ~s|#{name} from "#{old}" to "#{new}"|
    else
      :error -> []
    end
  end

  @doc "The major version that a range starts at, or `nil` for a path, a link or a tag."
  @spec major(term()) :: non_neg_integer() | nil
  def major(spec) do
    case is_binary(spec) && Regex.run(~r/^\s*(?:\^|~|>=?|=)?\s*v?(\d+)/, spec) do
      [_, major] -> String.to_integer(major)
      _ -> nil
    end
  end

  defp require_package({section, name, wanted, minimum}, package) do
    case Enum.find(["dependencies", "devDependencies"], &get(get(package, &1), name)) do
      nil ->
        {:object, pairs} = get(package, section) || {:object, []}
        # npm keeps each section sorted.
        {before, rest} = Enum.split_while(pairs, fn {other, _} -> other < name end)
        put(package, section, {:object, before ++ [{name, wanted} | rest]})

      found ->
        current = major(get(get(package, found), name))

        if minimum && current && current < minimum,
          do: put(package, found, put(get(package, found), name, wanted)),
          else: package
    end
  end

  defp rewrite(content, same, same), do: content
  defp rewrite(_content, _old, new), do: encode(new)

  @doc """
  Adds what `tsconfig.json` lacks to type-check an island: Solid's JSX, resolution that reads the `exports` of a
  package, and `solid/`. Removes the `baseUrl` and `paths` that `mix phx.new` writes, which TypeScript 7 refuses.
  Comment lines before the object are kept.
  """
  @spec tsconfig(String.t()) :: result()
  def tsconfig(content) do
    {header, body} = header(content)

    with {:ok, {:object, _} = config} <- decode(body),
         options = get(config, "compilerOptions") || {:object, []},
         :ok <- jsx(options) do
      cleaned = phoenix_paths(options)
      merged = config |> put("compilerOptions", solid_options(cleaned)) |> include()
      # The note that `mix phx.new` writes above its `paths` is about them.
      header = if cleaned != options and header =~ "generic paths alias", do: "", else: header

      {:ok, if(merged == config, do: content, else: header <> encode(merged))}
    else
      {:conflict, reason} ->
        {:manual, reason, tsconfig_lines()}

      _ ->
        {:manual, "it is not plain JSON, and rewriting it would drop your comments",
         tsconfig_lines()}
    end
  end

  defp tsconfig_lines do
    [
      ~s|"compilerOptions": "jsx": "preserve", "jsxImportSource": "@solidjs/web", "preserveSymlinks": true|,
      ~s|"compilerOptions": "module": "preserve", "moduleResolution": "bundler", "noEmit": true|,
      ~s|"include": "solid/**/*"|
    ]
  end

  defp header(content) do
    {comments, rest} =
      content
      |> String.split("\n")
      |> Enum.split_while(&(String.trim(&1) == "" or String.starts_with?(String.trim(&1), "//")))

    {Enum.map_join(comments, &(&1 <> "\n")), Enum.join(rest, "\n")}
  end

  # Another library's JSX, such as React's, would stop type-checking.
  defp jsx(options) do
    source = get(options, "jsxImportSource")
    jsx = get(options, "jsx")

    cond do
      source not in [nil, "@solidjs/web"] ->
        {:conflict,
         ~s|its "jsxImportSource" is "#{source}", for another library. Keep it, and give `assets/solid/` a | <>
           "tsconfig.json of its own with these"}

      jsx not in [nil, "preserve"] ->
        {:conflict,
         ~s|its "jsx" is "#{jsx}", and Solid's plugin needs "preserve". If another library needs yours, give | <>
           "`assets/solid/` a tsconfig.json of its own with these"}

      true ->
        :ok
    end
  end

  defp phoenix_paths({:object, pairs} = options) do
    if get(options, "baseUrl") in [nil, "."] and
         get(options, "paths") == {:object, [{"*", ["../deps/*"]}]},
       do: {:object, Enum.reject(pairs, &(elem(&1, 0) in ["baseUrl", "paths"]))},
       else: options
  end

  defp solid_options(options) do
    options =
      [
        {"target", "es2022"},
        {"jsx", "preserve"},
        {"jsxImportSource", "@solidjs/web"},
        {"noEmit", true},
        {"skipLibCheck", true}
      ]
      |> Enum.reduce(options, fn {key, value}, options ->
        if get(options, key) == nil, do: put(options, key, value), else: options
      end)
      |> put("preserveSymlinks", true)

    resolution = get(options, "moduleResolution")

    if is_binary(resolution) and String.downcase(resolution) in ["bundler", "node16", "nodenext"] do
      options
    else
      options |> put("module", "preserve") |> put("moduleResolution", "bundler")
    end
  end

  defp include(config) do
    case get(config, "include") do
      [_ | _] = include ->
        if Enum.any?(include, &Regex.match?(~r/^(\.\/)?(solid\b|\*\*)/, &1)),
          do: config,
          else: put(config, "include", include ++ ["solid/**/*"])

      _ ->
        config
    end
  end
end
