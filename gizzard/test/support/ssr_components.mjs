// A server bundle made of the library's own server build, `priv/static/server.js`, and of components that do what an
// application's component can do wrong on the server. Written without JSX and without Vite: only the client manifest,
// which the Vite plugin supplies, has to be stood in for.
import { registerHooks } from "node:module";

registerHooks({
  resolve: (specifier, context, next) =>
    specifier === "virtual:solid-manifest"
      ? { url: "data:text/javascript,export default {}", shortCircuit: true }
      : next(specifier, context),
});

const { defineIslands, useLive } = await import("../../priv/static/server.js");
const { createComponent, createMemo, Errored } = await import("solid-js");

const wait = (ms) =>
  new Promise((resolve) => {
    setTimeout(resolve, ms);
  });

// Waits for what `load` resolves with, as a component that fetches its data does, and shows it.
const reads =
  (load, show = () => "read") =>
  (props) => {
    const live = useLive();
    const data = createMemo(() => load({ props, live }));
    return ["static ", () => show(data())];
  };

class Money {}

const components = {
  good: () => `good ${process.pid}`,
  slow: reads(
    async () => {
      await wait(120);
      return `slow ${process.pid}`;
    },
    (text) => text,
  ),

  // Read an event's reply while they render.
  reads_event: reads(({ props }) => props.on_load({})),
  reads_push: reads(({ live }) => live.pushEvent("load")),
  reads_push_to: reads(({ live }) => live.pushEventTo("#a", "load")),
  // Tells the server something, and does not wait for a reply.
  sends_event: (props) => {
    void props.on_load({});
    return "sent";
  },

  // Data that Solid cannot send to the browser.
  gives_function: reads(async () => () => 1),
  gives_instance: reads(async () => new Money()),
  gives_symbol: reads(async () => Symbol("s")),
  gives_module: reads(() => import("node:path")),

  // Catches its own error, and shows nothing in its place.
  handles_error: () =>
    createComponent(Errored, {
      fallback: "",
      get children() {
        throw new Error("handled");
      },
    }),

  // Leave a promise that nobody waits for.
  forgets_fetch: () => {
    void fetch("/api/x");
    return `forgot ${process.pid}`;
  },
  forgets_late: () => {
    void wait(60).then(() => {
      throw new Error("late");
    });
    return `forgot ${process.pid}`;
  },
  throws_later: () => {
    setTimeout(() => {
      throw new Error("from a timer");
    }, 60);
    return `forgot ${process.pid}`;
  },
};

let imports = 0;

const registry = {
  throws_on_import: {
    schema: "S",
    load: async () => {
      imports += 1;
      throw new Error(`import ${imports}`);
    },
  },
};
for (const [name, component] of Object.entries(components)) {
  registry[name] = { schema: "S", load: async () => ({ default: component }) };
}

export const { render } = defineIslands(registry);
