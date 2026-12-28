# Events and pushes

`event` declares what an island sends to its LiveView, `reply:` types the answer, and `push` declares what the
server can send to one island by its DOM id:

<!-- code: examples/demo/lib/demo_web/islands.ex#cart -->
```elixir
@doc "The shopping cart. Renders assets/solid/Cart.tsx."
attr :items, {:list, {LineItem, [:id, :name, :qty, :price]}}, required: true
attr :currency, :string, values: ~w(EUR USD), default: "EUR"
event :remove, %{id: :string}
event :set_qty, %{id: :string, qty: :integer}, reply: %{qty: :integer}
push :highlight, %{id: :string}
solid :cart
```
<!-- /code -->

The call site names a LiveView event for each `event`, as for `phx-click`, and warns at compile time if it does
not. The events arrive in your own `handle_event/3`:

<!-- code: examples/demo/lib/demo_web/live/shop_live.ex#events -->
```elixir
def handle_event("remove_item", %{"id" => id}, socket) when is_binary(id) do
  {:noreply, update(socket, :items, fn items -> Enum.reject(items, &(&1.id == id)) end)}
end

# The payload is untrusted: match and guard what you take.
def handle_event("set_qty", %{"id" => id, "qty" => qty}, socket)
    when is_binary(id) and is_integer(qty) and qty > 0 do
  socket
  |> update(:items, &set_qty(&1, id, qty))
  |> reply_cart(:set_qty, %{qty: qty})
end


def handle_event("restock", _params, socket) do
  case socket.assigns.items do
    [first | _] -> {:noreply, push_cart(socket, "cart", :highlight, %{id: first.id})}
    [] -> {:noreply, socket}
  end
end
```
<!-- /code -->

**The payload of an event is untrusted input.** Gizzard does not check or cast it on the server: it arrives with
string keys, as the browser sent it, and anyone can send anything. Match and guard what you take, cast it, for
example with an Ecto changeset or an Ash action, and check that this user may do it.

`reply_<island>` and `push_<island>` send only declared fields. A key that the shape does not name, or a struct
where it declares a map, raises `Gizzard.EncodeError`, and nothing is sent. The Elixir compiler warns about a wrong
payload or a misspelt name.

In a LiveComponent, add `phx-target={@myself}` to the call, and the island's events go to the component.

## In the component

`props.on_<name>(payload)` returns a promise. Solid's `action` and `createOptimisticStore` show a change before
the server has answered, and take it back if it fails:

<!-- code: examples/demo/assets/solid/Cart.tsx#optimistic -->
```tsx
// A copy, because props are read-only and the optimistic store is written to.
const [items, setItems] = createOptimisticStore(() => [...props.items], []);

const remove = action(function* (id: string) {
  setItems((draft) => {
    draft.splice(
      draft.findIndex((item) => item.id === id),
      1,
    );
  });
  yield props.on_remove({ id }); // Rejects without a reply: the row comes back.
});
```
<!-- /code -->

Three things keep such a change from flickering:

- **Answer with the change.** The optimistic value goes when the promise resolves. So change the assign or the stream
  in the same `handle_event/3` that replies. If the change only comes back as a broadcast of your own, it arrives
  after the reply, and the old value shows in between.
- **Write other signals in `onFlush(() => ...)`.** Solid holds back what a handler writes together with the start of
  an action, such as clearing an input, until the action has ended.
- **Do not search or sort an optimistic list in the memo or store that `<For>` shows.** In Solid 2.0.6 the list loses
  the optimistic row when another signal that it depends on changes meanwhile. Hide the rows inside `<For>`, or keep
  the changes that wait for an answer in a signal of your own, as `examples/demo/assets/solid/Board.tsx` does.

A reply resolves the promise:

<!-- code: examples/demo/assets/solid/Cart.tsx#reply -->
```tsx
const more = async (id: string, qty: number) => {
  const reply = await props.on_set_qty({ id, qty });
  setNote(`Now ${reply.qty}`);
};
```
<!-- /code -->

`useServerEvent` subscribes to a push, and unsubscribes when the island goes:

<!-- code: examples/demo/assets/solid/Cart.tsx#push -->
```tsx
useServerEvent<CartPushes>("highlight", (push) => setLit(push.id));
```
<!-- /code -->

An island with several pushes names the one it listens for twice:
`useServerEvent<CartPushes, "highlight">("highlight", ...)`.

## When a promise settles

It resolves once the changes that the same reply made are in the island's props, also while a surrounding
`phx-change` form is locked. It rejects if there is no reply: the LiveView is disconnected or crashes, the push
times out, or the island is not inside a LiveView, such as one in the root layout or a controller's page. An event
called before the LiveView has joined waits for it.

**Keep an island that pushes events or listens for pushes out of a `phx-change` form.** LiveView locks such a form
until the server has answered its last change. The reply to an event that the island pushes meanwhile ends that
lock early, although the server has not seen the change. And a push is not held back by the lock, so it can arrive
before the props that it talks about.

## The rest of the LiveView

- `<Link navigate="/shop">` and `<Link patch="/shop?sort=price">` are live navigation, as `<.link>`. A URL that
  `<.link>` refuses, such as a `javascript:` one, leaves a link that leads nowhere, and logs `GZ415`.
- `useLive()` gives `connected()`, `generation()`, which changes when a new process on the server answers,
  `pushEvent`, `pushEventTo`, `js()`, `navigate` and `patch`.
- A JS command is a prop: `attr :close, Phoenix.LiveView.JS` arrives as a function.
