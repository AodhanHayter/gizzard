// Hand-written stand-ins for what Gizzard's runtime does with forms, for the spikes of phase 6. They use only
// the DOM and LiveView, so that `spike-forms.spec.ts` shows what LiveView does with the controls of an island.
import type { Hook, HooksOptions } from "phoenix_live_view";

/** Adds and removes a control, as a component's `<Show>` would. */
const SpikeControls: Hook = {
  mounted() {
    this.el.querySelector("#add")?.addEventListener("click", () => {
      const input = document.createElement("input");
      input.id = "added";
      input.name = "f[added]";
      input.setAttribute("form", "spike");
      this.el.append(input);
    });
    this.el.querySelector("#remove")?.addEventListener("click", () => {
      this.el.querySelector("#added")?.remove();
    });
  },
};

interface SpikeRow {
  name: string | null;
  field: string;
  hidden: Array<[string, string]>;
}

function parse<Value>(text: string | undefined): Array<Value> {
  const value: unknown = JSON.parse(text ?? "[]");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the spike page wrote this text
  return value as Array<Value>;
}

function control(name: string, value: string, type: string): HTMLInputElement {
  const input = document.createElement("input");
  input.type = type;
  input.name = name;
  input.value = value;
  input.autocomplete = "off";
  input.setAttribute("form", "spike");
  return input;
}

// The params that a list operation sends: the ones that `inputs_for` sends for Ecto, and those of AshPhoenix.
function operation(
  source: string,
  rows: number,
  op: string,
  index: number,
): Array<HTMLInputElement> {
  const all = Array.from({ length: rows }, (_, row) => row);
  if (source === "ecto") {
    const order = [...all];
    if (op === "front") {
      order.unshift(...order.splice(index, 1));
    }
    const sort = order.map((row) => control("f[lines_sort][]", String(row), "hidden"));
    if (op === "add") {
      sort.push(control("f[lines_sort][]", "new", "hidden"));
    }
    if (op === "remove") {
      return [...sort, control("f[lines_drop][]", String(index), "hidden")];
    }
    return sort;
  }
  if (op === "add") {
    return [control("f[_add_lines]", "end", "hidden")];
  }
  if (op === "remove") {
    return [control("f[_drop_lines][]", String(index), "hidden")];
  }
  // AshPhoenix reads the value at position i as the new position of row i.
  const moved = [...all];
  moved.unshift(...moved.splice(index, 1));
  return all.map((row) => control("f[_sort_lines][]", String(moved.indexOf(row)), "hidden"));
}

function renderRows(el: HTMLElement): void {
  const container = el.querySelector("#rows");
  const rows = parse<SpikeRow>(el.dataset["rows"]);
  const source = el.dataset["source"] ?? "";
  const hidden = parse<[string, string]>(el.dataset["hidden"]).map(([name, value]) =>
    control(name, value, "hidden"),
  );
  // Without a drop param, Ecto takes a list with no rows as not sent, and keeps what it had.
  if (rows.length === 0 && source === "ecto") {
    hidden.push(control("f[lines_drop][]", "", "hidden"));
  }
  const send = (op: string, index: number) => {
    const inputs = operation(source, rows.length, op, index);
    el.append(...inputs);
    inputs[0]?.dispatchEvent(new Event("input", { bubbles: true }));
    // `SpikeNested.updated` removes them once the server has answered.
    for (const input of inputs) {
      input.dataset["operation"] = "";
    }
  };
  container?.replaceChildren(
    ...hidden,
    ...rows.map((row, index) => {
      const line = document.createElement("p");
      const name = control(row.field, row.name ?? "", "text");
      name.className = "line";
      line.append(...row.hidden.map(([key, value]) => control(key, value, "hidden")), name);
      for (const op of ["remove", "front"]) {
        const button = document.createElement("button");
        button.type = "button";
        button.className = op;
        button.textContent = op;
        button.addEventListener("click", () => {
          send(op, index);
        });
        line.append(button);
      }
      return line;
    }),
  );
  const add = el.querySelector<HTMLButtonElement>("#add");
  if (add !== null) {
    add.onclick = () => {
      send("add", rows.length);
    };
  }
}

const SpikeNested: Hook = {
  mounted() {
    renderRows(this.el);
  },
  updated() {
    for (const input of this.el.querySelectorAll("[data-operation]")) {
      input.remove();
    }
    renderRows(this.el);
  },
};

const SpikeUploads: Hook = {
  mounted() {
    // LiveView patches only `data-*` on an ignored element, and the ref of an upload is new on each mount.
    this.el.querySelector("#drop")?.setAttribute("phx-drop-target", this.el.dataset["docs"] ?? "");
    this.el.querySelector("#pick")?.addEventListener("click", () => {
      document.getElementById(this.el.dataset["docs"] ?? "")?.click();
    });
    this.el.querySelector("#add")?.addEventListener("click", () => {
      const files = new DataTransfer();
      files.items.add(new File(["from a hook"], "hook.txt", { type: "text/plain" }));
      this.upload("docs", files.files);
    });
  },
};

export const spikeHooks: HooksOptions = { SpikeControls, SpikeNested, SpikeUploads };
