# What server rendering costs. Run it once the test application is built:
#
#   npm run build && npm run build:test-app
#   MIX_ENV=test mix run test/bench/ssr.exs
#
# Overhead: one request through the plug, with `Plug.Test`, so no socket is in the time. Each page is timed three
# ways in turn: without an adapter, with one that answers at once (finding and splicing), and with the Node pool.
# Latency: `Gizzard.SSR.Node.render/2` for one page's islands, at several numbers of callers at once, on a pool
# with the default size and budget. Both check that the work was done.

alias Gizzard.SSR.Node, as: Pool
alias Gizzard.TestApp

defmodule Instant do
  @behaviour Gizzard.SSR.Adapter

  def child_spec(_), do: %{id: __MODULE__, start: {Function, :identity, [:ignore]}}

  def render(batch, _) do
    islands = Map.new(batch, &{&1.id, {:ok, "<section><p>#{&1.id}</p></section>"}})
    {:ok, %{script: "<script></script>", preload: ["/assets/a.js"], islands: islands}}
  end
end

defmodule Bench do
  @iterations 300
  @warmup 30

  def island(n) do
    Phoenix.LiveViewTest.__render_component__(
      nil,
      &TestApp.Islands.counter/1,
      %{id: "c#{n}", label: "island #{n}", count: n},
      []
    )
  end

  # A page of about `bytes` bytes, with `islands` islands spread over it.
  def page(bytes, islands) do
    row = fn n ->
      ~s(<div class="row" id="row-#{n}"><p>Order line #{n}, a description of ordinary length</p></div>\n)
    end

    hosts = for n <- 1..islands//1, do: island(n)
    rows = div(bytes - IO.iodata_length(hosts), byte_size(row.(1000)))
    per = max(div(rows, max(islands, 1)), 1)

    body =
      1..rows
      |> Enum.chunk_every(per)
      |> Enum.with_index()
      |> Enum.map(fn {chunk, i} -> [Enum.map(chunk, row), Enum.at(hosts, i, "")] end)

    IO.iodata_to_binary(["<!DOCTYPE html><html><head></head><body>", body, "</body></html>"])
  end

  def request(body, adapter) do
    Application.put_env(:gizzard, :ssr, adapter)

    Plug.Test.conn(:get, "/")
    |> Gizzard.SSR.call(nil)
    |> Plug.Conn.put_resp_content_type("text/html")
    |> Plug.Conn.send_resp(200, body)
    |> Map.fetch!(:resp_body)
    |> IO.iodata_to_binary()
  end

  def overhead(body, islands, adapters) do
    samples =
      for i <- 1..(@warmup + @iterations), {name, adapter} <- adapters, reduce: %{} do
        samples ->
          micros = timed(body, adapter, if(adapter, do: islands, else: 0))

          if i > @warmup,
            do: Map.update(samples, name, [micros], &[micros | &1]),
            else: samples
      end

    Map.new(samples, fn {name, times} -> {name, quantiles(times)} end)
  end

  # A process of its own, as a request has, so that no run collects the garbage of another.
  defp timed(body, adapter, filled) do
    {micros, out} =
      Task.async(fn -> :timer.tc(fn -> request(body, adapter) end) end) |> Task.await()

    ^filled = length(String.split(out, "<solid-island ssr")) - 1
    micros
  end

  def quantiles(times) do
    sorted = Enum.sort(times)
    at = fn q -> Enum.at(sorted, round(q * (length(sorted) - 1))) / 1000 end
    %{p10: at.(0.1), p50: at.(0.5), p90: at.(0.9), p99: at.(0.99)}
  end

  def latency(batch, concurrency, total) do
    call = fn _ ->
      :timer.tc(fn -> Pool.render(batch, nonce: nil) end)
    end

    Enum.each(1..50, call)
    started = System.monotonic_time(:microsecond)

    results =
      1..total
      |> Task.async_stream(call, max_concurrency: concurrency, timeout: 60_000)
      |> Enum.map(fn {:ok, result} -> result end)

    wall = (System.monotonic_time(:microsecond) - started) / 1_000_000

    ok =
      Enum.count(results, fn
        {_, {:ok, %{islands: islands}}} ->
          map_size(islands) == length(batch) and Enum.all?(islands, &match?({_, {:ok, _}}, &1))

        _ ->
          false
      end)

    %{
      concurrency: concurrency,
      times: quantiles(Enum.map(results, &elem(&1, 0))),
      per_second: round(total / wall),
      errors: total - ok
    }
  end
end

bundle = TestApp.bundle("server/server.mjs")
{:ok, _} = Pool.start_link(bundle: bundle)
Process.sleep(1_000)

adapters = [off: nil, instant: Instant, node: {Pool, bundle: bundle}]

IO.puts("overhead, ms per request (p50, with p10 and p90), #{300} requests each")

for bytes <- [10_000, 100_000, 1_000_000], islands <- [0, 20] do
  body = Bench.page(bytes, islands)
  result = Bench.overhead(body, islands, adapters)

  line =
    for {name, _} <- adapters do
      %{p50: p50, p10: p10, p90: p90} = result[name]
      "#{name} #{p50} (#{p10}-#{p90})"
    end

  IO.puts("  #{byte_size(body)} bytes, #{islands} islands: #{Enum.join(line, "  ")}")
end

schema = Gizzard.Island.schema(Enum.find(TestApp.Islands.__gizzard__(), &(&1.name == :counter)))

batch = fn count ->
  for n <- 1..count do
    attributes = %{"data-schema" => schema, "data-p-label" => ~s("x"), "data-p-count" => "#{n}"}
    %{id: "c#{n}", name: "counter", attributes: attributes, rows: %{}}
  end
end

IO.puts("Node pool, #{min(System.schedulers_online(), 4)} processes, 3 runs of 2000 renders each")

for count <- [1, 20], concurrency <- [1, 8, 64], run <- 1..3 do
  r = Bench.latency(batch.(count), concurrency, 2_000)

  IO.puts(
    "  #{count} islands, #{concurrency} callers, run #{run}: p50 #{r.times.p50} ms, p99 #{r.times.p99} ms, " <>
      "#{r.per_second} pages/s, errors #{r.errors}"
  )
end
