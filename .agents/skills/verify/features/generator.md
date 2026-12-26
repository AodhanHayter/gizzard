# The generator declares an island and writes its component

`mix gizzard.gen.island NAME [name:type ...]` adds the declaration to the islands module, writes a `.tsx` that uses
the generated props type, and writes `gizzard.gen.ts` again. It refuses a taken name and writes nothing.

## Driving it

Preconditions: an application from [installer.md](installer.md), started with `app.sh start`.

```sh
app=$(.agents/skills/verify/scripts/app.sh dir)
devenv shell -- bash -c 'cd "$1" && mix gizzard.gen.island price_tag label:string cents:integer' _ "$app"
devenv shell -- bash -c 'cd "$1" && mix gizzard.gen.island price_tag; echo "exit=$?"' _ "$app"
```

The first says `Declared <.price_tag>`. The second says `GZ902` and `Nothing was written`, and exits 1.

Then, with the edit tool, add `<.price_tag label="Tea" cents={250} />` under `<.hello name={@name} />` in
`$app/lib/my_app_web/live/hello_live.ex`, and drive the page:

```sh
node .agents/skills/verify/scripts/drive.mjs /gizzard --base http://localhost:4000 --name generated --expect '#price_tag dd=Tea'
curl -s http://localhost:4000/gizzard | grep -o '<solid-island ssr[^>]*data-name="price_tag"'
```

The `curl` line shows that the server rendered the new island.

## Gotchas

- `test/install/generator_test.exs` checks `tsc` and `--warnings-as-errors` too.
