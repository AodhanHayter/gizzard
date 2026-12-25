// assets/solid/Todos.tsx
import { action, createOptimisticStore, createSignal, For, Show } from "solid-js";

import type { TodosProps } from "./gizzard.gen";

export default function Todos(props: TodosProps) {
  // A copy, because props are read-only and the optimistic store is written to.
  const [todos, setTodos] = createOptimisticStore(() => [...props.todos], []);
  const [failed, setFailed] = createSignal(false);
  let input: HTMLInputElement | undefined;

  const add = action(function* (title: string) {
    const todo = { id: crypto.randomUUID(), title };
    setTodos((draft) => {
      draft.push(todo);
    });
    yield props.on_add(todo);
  });

  const remove = action(function* (id: string) {
    setTodos((draft) => {
      draft.splice(
        draft.findIndex((todo) => todo.id === id),
        1,
      );
    });
    yield props.on_remove({ id });
  });

  // An action fails when the event gets no reply, and its optimistic change is undone.
  const run = async (work: Promise<void>) => {
    setFailed(false);
    try {
      await work;
    } catch {
      setFailed(true);
    }
  };

  return (
    <section>
      <ul>
        <For each={todos}>
          {(todo) => (
            <li>
              <span>{todo.title}</span>
              <button type="button" onClick={() => void run(remove(todo.id))}>
                Remove
              </button>
            </li>
          )}
        </For>
      </ul>
      <input ref={input} aria-label="New todo" />
      <button type="button" class="add" onClick={() => void run(add(input?.value ?? ""))}>
        Add
      </button>
      <Show when={failed()}>
        <p role="alert">Not saved. Try again.</p>
      </Show>
    </section>
  );
}
