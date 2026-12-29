# Testing

`Gizzard.Test` reads what an island receives, and speaks for it, without a browser:

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#setup -->
```elixir
import Gizzard.Test
import Phoenix.LiveViewTest
```
<!-- /code -->

## Props and events

`island/2` finds an island by DOM id or name, `props/1` reads its props and the rows of its streams, and `emit/3`
checks an event and its payload against the declaration and sends it as the component would:

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#props -->
```elixir
test "the cart gets its lines, and a removed one goes", %{conn: conn} do
  {:ok, view, _html} = live(conn, ~p"/shop")

  cart = island(view, "cart")
  assert %{"items" => [%{"name" => "Tea", "price" => "3.90"} | _]} = props(cart)

  # `emit/3` checks the event and its payload against the declaration.
  emit(cart, :remove, %{id: "tea"})
  assert %{"items" => [%{"name" => "Cup"} | _]} = props(island(view, "cart"))
end
```
<!-- /code -->

An island is read as the page is when `island/2` is called: call it again after an update.

## Pushes

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#push -->
```elixir
test "a restock is pushed to the cart", %{conn: conn} do
  {:ok, view, _html} = live(conn, ~p"/shop")

  render_click(view, "restock")

  assert_push(island(view, "cart"), :highlight, %{id: id})
  assert id == "tea"
end
```
<!-- /code -->

## Streams

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#stream -->
```elixir
test "the feed's rows are the stream's", %{conn: conn} do
  {:ok, view, _html} = live(conn, ~p"/feed")

  view |> form("#say", %{text: "Hello"}) |> render_submit()

  assert %{"activity" => [%{"text" => "Hello"}, %{"text" => "Opened the feed"}]} =
           props(island(view, "feed"))
end
```
<!-- /code -->

## Slots

A slot is a portal, so `element/2` cannot click inside it. Read it with `slot_html/2`, and send its event to the
view. Give `island/2` the view, or an element around the island, but not the island's own element: its slots and
streams are beside it.

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#slot -->
```elixir
test "a slot is read with slot_html, and clicked through the view", %{conn: conn} do
  {:ok, view, _html} = live(conn, ~p"/panel")
  assert slot_html(island(view, "panel"), :footer) =~ "Add one"

  # A slot is a portal, which `element/2` cannot see into.
  render_click(view, "add")

  assert slot_html(island(view, "panel"), :inner_block) =~ "1 orders"
end
```
<!-- /code -->

## Forms

The controls are not inside the `<form>` in the HTML that `LiveViewTest` sees, so send their params to the event and
read the form from the island:

<!-- code: ../examples/demo/test/demo_web/islands_test.exs#form -->
```elixir
test "the signup validates and saves", %{conn: conn} do
  {:ok, view, _html} = live(conn, ~p"/signup")

  # The controls are not inside the `<form>` that the test sees, so their params go with the event.
  render_change(view, "validate", %{"signup" => %{"email" => "", "password" => "hunter2"}})

  %{"form" => form} = props(island(view, "signup"))
  assert [_ | _] = form["fields"]["email"]["errors"]
  # A write-only field never comes back.
  assert form["fields"]["password"]["value"] == ""

  render_submit(view, "save", %{"signup" => %{"email" => "a@b.c"}})
  assert render(view) =~ "Saved a@b.c"
end
```
<!-- /code -->

## Run them

The components themselves are checked by `tsc`, and a browser test can drive them. In CI:

<!-- code: ../examples/demo/commands.sh#ci -->
```sh
mix compile --warnings-as-errors
mix test
npm --prefix assets exec tsc -- -p assets
```
<!-- /code -->

A test renders the root layout, which `phoenix_vite` reads Vite's manifest for. The installer keeps tests passing
before anything is built by giving the test endpoint a `:vite` watcher, which links the development server's files
and does not run:

<!-- code: ../examples/demo/config/test.exs#test_assets -->
```elixir
# The layout links the development server's files, so a test run needs no built assets. The server is off, so
# the watcher does not run.
watchers: [vite: {PhoenixVite.Npm, :run, [:vite, ~w(dev)]}]
```
<!-- /code -->
