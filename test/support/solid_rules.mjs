// What the usage rules say about Solid 2, run against the installed `solid-js`: its browser build in development, as
// `test/gizzard/usage_rules_test.exs` starts it. The rules take their snippets from the regions here.
import assert from "node:assert/strict";

// region: imports
import { createEffect, createMemo, createRoot, createSignal, createStore, flush } from "solid-js";
// endregion

const version = (await import("solid-js/package.json", { with: { type: "json" } })).default.version;
assert.match(version, /^2\.0\./u);

// Solid logs its diagnostics, and throws for some.
const diagnostics = [];
for (const level of ["warn", "error"]) {
  console[level] = (...args) => diagnostics.push(args.join(" "));
}

createRoot(() => {
  const [count] = createSignal(1);

  // An effect has a compute that tracks and an apply that acts.
  assert.throws(() => {
    // region: effect_wrong
    createEffect(() => {
      console.log(count());
    });
    // endregion
  });

  const seen = [];
  // region: effect_right
  createEffect(
    () => count(),
    (value) => {
      seen.push(value);
    },
  );
  // endregion
  flush();
  assert.deepEqual(seen, [1]);
});

// A write is read after the next flush. Writes happen outside a component's body, as in an event handler.
{
  // region: lag
  const [count, setCount] = createSignal(0);
  setCount(1);
  const before = count(); // still 0
  flush();
  const after = count(); // 1
  // endregion
  assert.deepEqual([before, after], [0, 1]);
}

// A store is written through its draft.
{
  // region: store
  const [store, setStore] = createStore({ user: { name: "A" } });
  setStore((draft) => {
    draft.user.name = "B";
  });
  // endregion
  flush();
  assert.equal(store.user.name, "B");
}

createRoot(() => {
  // A write inside a computation throws in development.
  const [count] = createSignal(1);
  const [, setDouble] = createSignal(0);
  assert.throws(() => {
    createMemo(() => setDouble(count() * 2))();
  });
});

// Props are read, not destructured: destructuring reads each once.
{
  const [name, setName] = createSignal("Ann");
  const props = {
    get name() {
      return name();
    },
  };
  let once;
  let label;
  createRoot(() => {
    // region: destructure_wrong
    const { name: first } = props;
    // endregion
    // region: destructure_right
    const greeting = createMemo(() => `Hello, ${props.name}`);
    // endregion
    once = first;
    label = greeting;
  });
  setName("Bea");
  flush();
  assert.equal(once, "Ann");
  assert.equal(label(), "Hello, Bea");
}

// What the rules say is gone, is gone.
const solid = await import("solid-js");
for (const gone of [
  "createResource",
  "onMount",
  "Suspense",
  "SuspenseList",
  "ErrorBoundary",
  "Index",
  "batch",
  "mergeProps",
  "splitProps",
  "createComputed",
  "startTransition",
]) {
  assert.equal(solid[gone], undefined, gone);
}
for (const name of [
  "For",
  "Show",
  "Loading",
  "Errored",
  "Repeat",
  "createOptimisticStore",
  "action",
  "onSettled",
]) {
  assert.notEqual(solid[name], undefined, name);
}
for (const path of ["solid-js/store", "solid-js/web"]) {
  await assert.rejects(import(path), path);
}

process.stdout.write("ok\n");
