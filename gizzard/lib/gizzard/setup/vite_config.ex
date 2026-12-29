defmodule Gizzard.Setup.ViteConfig do
  @moduledoc false
  # The application's Vite configuration: `gizzard(solid)` in `plugins`, and with server rendering `server.origin`,
  # without which an island with a `lazy()` part renders again in the browser during development.

  alias Gizzard.Setup.Source
  alias Gizzard.Setup.Step

  @solid "@solidjs/vite-plugin"
  @gizzard "gizzard/vite"
  # Vite's own.
  @port 5173

  @doc "The names that a configuration in `directory` can have."
  @spec paths(Path.t()) :: [Path.t()]
  def paths(directory),
    do:
      for(
        extension <- ~w(mjs js ts mts cjs cts),
        do: Path.join(directory, "vite.config.#{extension}")
      )

  @doc """
  The steps for the configuration. `origin: port` adds the step for server rendering, with the port of the
  development server, or `:unknown`.
  """
  @spec steps(binary(), keyword()) :: [Step.t()]
  def steps(content, options \\ []) do
    source = Source.js(content)
    config = config(source)
    port = options[:origin]

    plugins(source, config) ++ if(port, do: [origin_step(source, config, port)], else: [])
  end

  @doc "The port of the development server, or `:unknown` where the text does not say it."
  @spec port(binary()) :: pos_integer() | :unknown
  def port(content) do
    source = Source.js(content)

    case server(source, config(source)) do
      :none -> @port
      :unclear -> :unknown
      server -> port(source, server)
    end
  end

  defp port(source, server) do
    case {Source.property(source, server, "https"), Source.property(source, server, "port")} do
      {:none, :none} ->
        @port

      {:none, {:value, _, text}} ->
        if text =~ ~r/\A\d+\z/, do: String.to_integer(text), else: :unknown

      _ ->
        :unknown
    end
  end

  @doc "Whether the configuration names the built files itself, so that a layout can load them by a fixed name."
  @spec names_files?(binary()) :: boolean()
  def names_files?(content), do: Source.uses(Source.js(content), "entryFileNames") != []

  @doc """
  Whether a build empties `priv/static/` and fills it from `assets/public/`, as `phoenix_vite` writes it. `false` where
  the text does not say so, or gives another directory for the public files.
  """
  @spec empties_static?(binary()) :: boolean()
  def empties_static?(content) do
    %{code: code} = Source.js(content)

    code =~ ~r/\bemptyOutDir:\s*true\b/ and code =~ ~r/\boutDir:\s*["']\.\.\/priv\/static\/?["']/ and
      not (code =~ ~r/\bpublicDir\b/)
  end

  @doc "Whether a build writes the manifest at its usual place, so that without one there was no build."
  @spec writes_manifest?(binary()) :: boolean()
  def writes_manifest?(content), do: Source.js(content).code =~ ~r/\bmanifest:\s*true\b/

  defp plugins(source, config) do
    imports = Source.imports(source)
    solid = default_import(imports, @solid)
    gizzard = default_import(imports, @gizzard)
    solid_name = solid || "solid"
    gizzard_name = gizzard || "gizzard"

    # `vite-plugin-solid` is for Solid 1, and beside the plugin for Solid 2 it compiles every component twice.
    safe? = not (source.code =~ ~r/["']vite-plugin-solid["']/)
    anchor = if safe?, do: after_imports(imports)

    [
      import_step(source, solid, solid_name, @solid, anchor),
      import_step(source, gizzard, gizzard_name, @gizzard, anchor),
      call_step(source, config, gizzard_name, solid_name, safe?)
    ]
  end

  defp default_import(:error, _from), do: nil

  defp default_import({:ok, imports}, from) do
    Enum.find_value(imports, fn import ->
      if import.from == from, do: Source.names(import)["default"]
    end)
  end

  defp after_imports({:ok, [_ | _] = imports}), do: List.last(imports).stop
  defp after_imports(_), do: nil

  defp import_step(source, found, name, from, anchor) do
    step = %Step{
      present?: found != nil,
      where: "with the other imports",
      line: ~s|import #{name} from "#{from}";|
    }

    cond do
      found ->
        step

      source.code =~ ~r/["']#{Regex.escape(from)}["']/ ->
        %{step | unclear: "it names #{from} in a way that Gizzard does not read"}

      anchor && Source.uses(source, name) == [] ->
        %{step | edit: {anchor, 0, step.line <> "\n"}, unclear: other_file(source)}

      true ->
        %{step | unclear: other_file(source)}
    end
  end

  # Part of the configuration may be there.
  defp other_file(source) do
    case Regex.run(~r/\b(?:from|import)\s*\(?\s*["'](\.[^"']*)["']/, source.code) do
      [_, path] -> "it imports #{path}, which was not read"
      nil -> nil
    end
  end

  defp call_step(source, config, gizzard, solid, safe?) do
    step = %Step{
      present?: false,
      where: "in `plugins`",
      line: "#{gizzard}(#{solid}),"
    }

    calls = calls(source, gizzard)
    list = plugin_list(source, config)

    cond do
      calls != [] ->
        called(step, calls, list, gizzard, solid)

      calls(source, solid) != [] ->
        %{step | where: "in `plugins`, in place of `#{solid}()`, which it applies itself"}

      list == nil ->
        %{
          step
          | unclear: "its `plugins` is not a list that is written in the exported configuration"
        }

      true ->
        at = elem(list, 0) + 1
        edit = if safe?, do: {at, 0, in_list(source, at, step.line)}
        %{step | edit: edit, unclear: other_file(source)}
    end
  end

  # The brackets of `plugins: [...]` in the exported object.
  defp plugin_list(source, config) do
    with {_, _} <- config,
         {:value, at, "[" <> _} <- Source.property(source, config, "plugins"),
         close when is_integer(close) <- Source.closing(source.skeleton, at) do
      {at, close}
    else
      _ -> nil
    end
  end

  defp calls(source, name) do
    for {start, stop} <- Source.uses(source, name),
        [{_, size}] <- [Regex.run(~r/\G\s*\(/, source.skeleton, offset: stop, return: :index)],
        open = stop + size - 1,
        close when is_integer(close) <- [Source.closing(source.skeleton, open)] do
      {start, String.trim(binary_part(source.code, open + 1, close - open - 1))}
    end
  end

  defp called(step, calls, list, gizzard, solid) do
    cond do
      Enum.any?(calls, fn {at, argument} -> argument == solid and inside?(at, list) end) ->
        %{step | present?: true}

      Enum.any?(calls, &(elem(&1, 1) == "")) ->
        %{step | where: "in `plugins`, in place of `#{gizzard}()`, which throws GZ701"}

      true ->
        %{
          step
          | unclear:
              "it calls `#{gizzard}(...)`, and not as `#{gizzard}(#{solid})` in the exported `plugins`"
        }
    end
  end

  defp inside?(_at, nil), do: false
  defp inside?(at, {open, close}), do: at > open and at < close

  defp in_list(source, at, line) do
    case Source.from(source.code, at) do
      "\n" <> rest -> "\n#{Source.indentation(rest)}#{line}"
      "]" <> _ -> String.trim_trailing(line, ",")
      _ -> "#{line} "
    end
  end

  defp origin_step(source, config, port) do
    step = %Step{
      present?: false,
      where: "in `server`",
      line: ~s|origin: "http://localhost:#{if port == :unknown, do: "<port>", else: port}",|
    }

    case server(source, config) do
      {open, _} = server ->
        case Source.property(source, server, "origin") do
          :none when port != :unknown ->
            %{step | edit: {open + 1, 0, in_server(source, open + 1, step.line)}}

          :none ->
            step

          :unclear ->
            %{step | unclear: "its `server` may take `origin` from something that was not read"}

          _ ->
            %{step | present?: true}
        end

      :none ->
        step

      :unclear ->
        %{
          step
          | unclear: "its `server` is not an object that is written in the exported configuration"
        }
    end
  end

  defp in_server(source, at, line) do
    case Source.from(source.code, at) do
      "\n" <> rest -> "\n#{Source.indentation(rest)}#{line}"
      _ -> " #{line}"
    end
  end

  # The braces of `server`, `:none` without it.
  defp server(source, config) do
    with {_, _} <- config,
         {:value, at, "{" <> _} <- Source.property(source, config, "server"),
         close when is_integer(close) <- Source.closing(source.skeleton, at) do
      {at, close}
    else
      :none -> :none
      _ -> :unclear
    end
  end

  # The braces of the object that the file exports: written there, given to `defineConfig`, returned by the function
  # that is, or named and written above. `nil` for anything else.
  defp config(source) do
    case Source.matches(source.skeleton, ~r/^[ \t]*export\s+default\b/m) do
      [{_, stop}] -> object(source, stop)
      _ -> nil
    end
  end

  defp object(source, at) do
    %{skeleton: skeleton} = source
    at = skip(skeleton, at, ~r/\G\s*(?:defineConfig\s*\(\s*)?/)
    arrow = skip(skeleton, at, ~r/\G(?:async\s*)?(?:\([^()]*\)|[\w$]+)\s*=>\s*\(?\s*/)

    cond do
      Source.from(skeleton, at) =~ ~r/\A\{/ -> braces(skeleton, at)
      arrow == at -> named(source, at)
      not (Source.from(skeleton, arrow) =~ ~r/\A\{/) -> nil
      binary_part(skeleton, at, arrow - at) =~ ~r/=>\s*\(/ -> braces(skeleton, arrow)
      true -> returned(skeleton, arrow)
    end
  end

  defp skip(skeleton, at, regex) do
    case Regex.run(regex, skeleton, offset: at, return: :index) do
      [{_, size} | _] -> at + size
      nil -> at
    end
  end

  defp braces(skeleton, open) do
    case Source.closing(skeleton, open) do
      nil -> nil
      close -> {open, close}
    end
  end

  # A function with one `return`, so that no other object is the configuration.
  defp returned(skeleton, open) do
    with {_, close} <- braces(skeleton, open),
         [[{at, size}]] <-
           Regex.scan(~r/\breturn\b\s*\(?\s*/, binary_part(skeleton, 0, close),
             offset: open,
             return: :index
           ),
         "{" <> _ <- Source.from(skeleton, at + size) do
      braces(skeleton, at + size)
    else
      _ -> nil
    end
  end

  defp named(source, at) do
    with [_, name] <-
           Regex.run(~r/\G([A-Za-z_$][\w$]*)\s*\)?\s*;?\s*\z/, source.skeleton, offset: at),
         [{_, stop}] <-
           Source.matches(
             source.skeleton,
             ~r/^(?:const|let|var)\s+#{Regex.escape(name)}\b[^=\n]*=\s*/m
           ),
         "{" <> _ <- Source.from(source.skeleton, stop) do
      braces(source.skeleton, stop)
    else
      _ -> nil
    end
  end
end
