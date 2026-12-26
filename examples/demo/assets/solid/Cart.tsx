// region: component
import { Link, useServerEvent } from "gizzard";
import { action, createOptimisticStore, createSignal, For, Show } from "solid-js";

import type { CartProps, CartPushes } from "./gizzard.gen";

export default function Cart(props: CartProps) {
  // region: optimistic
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
  // endregion

  const [note, setNote] = createSignal("");
  const [lit, setLit] = createSignal<string>();

  // region: push
  useServerEvent<CartPushes>("highlight", (push) => setLit(push.id));
  // endregion

  // An action fails when the event gets no reply, and its optimistic change is undone.
  const run = async (work: Promise<void>) => {
    try {
      await work;
    } catch {
      setNote("Not saved. Try again.");
    }
  };

  // region: reply
  const more = async (id: string, qty: number) => {
    const reply = await props.on_set_qty({ id, qty });
    setNote(`Now ${reply.qty}`);
  };
  // endregion

  return (
    <section>
      <ul>
        <For each={items}>
          {(item) => (
            <li class={["flex gap-2", { "bg-warning": lit() === item.id }]}>
              <span>
                {item.name} × {item.qty} at {item.price} {props.currency}
              </span>
              <button
                type="button"
                class="btn btn-xs"
                onClick={() => void run(more(item.id, (item.qty ?? 0) + 1))}
              >
                More {item.name}
              </button>
              <button type="button" class="btn btn-xs" onClick={() => void run(remove(item.id))}>
                Remove {item.name}
              </button>
            </li>
          )}
        </For>
      </ul>
      <Show when={note()}>
        <p role="status">{note()}</p>
      </Show>
      <p>
        Sort by{" "}
        <Link patch="/shop?sort=name" class="link">
          name
        </Link>{" "}
        or{" "}
        <Link patch="/shop?sort=price" class="link">
          price
        </Link>
      </p>
    </section>
  );
}
// endregion
