# Testing islands

`Gizzard.Test` reads an island's props and speaks for it, without a browser:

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

- Call `island/2` again after an update: an island is read as the page is then.
- `assert_push/3` matches a push, and `slot_html/2` reads a slot, which `element/2` cannot click: send the event to
  the view with `render_click/2`.
- Form controls are not inside the `<form>` that `LiveViewTest` sees: give the params to `render_change/3`.
- Check the components themselves with `tsc` and a browser test.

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
