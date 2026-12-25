// The rows of one `{:stream, _}` prop, mirrored from the stream container that LiveView keeps beside the island.
import { notJson } from "./diagnostics.js";
import { closestLock } from "./host.js";
import { parseRow } from "./json.js";
import type { Row } from "./json.js";
import { report } from "./report.js";

const isLocked = (el: Element): boolean => el.hasAttribute("data-phx-ref-lock");

export class RowMirror {
  readonly #id: string;
  readonly #host: string;
  // Each row element's text as parsed, so that only the rows that changed are parsed again.
  readonly #parsed = new WeakMap<Element, { raw: string; row: Row }>();
  readonly #observer: MutationObserver;
  #observed: Element | undefined;
  #rows: Array<Row> | undefined;

  /** `changed` is called when the container has changed and no lock holds it. */
  constructor(id: string, host: string, changed: () => void) {
    this.#id = id;
    this.#host = host;
    // LiveView sends no `updated` for a container that became empty. It applies deletes and resets to a locked
    // container at once and the rest with the unlock, so what is there under a lock is a state the server never
    // had.
    this.#observer = new MutationObserver(() => {
      const lock = this.#observed && closestLock(this.#observed, isLocked);
      if (lock) {
        this.#observer.observe(lock, { attributeFilter: ["data-phx-ref-lock"] });
      } else {
        changed();
      }
    });
  }

  /** The rows, or `undefined` if they are those of the last call. */
  read(): Array<Row> | undefined {
    const container = document.getElementById(this.#id);
    if (container === null) {
      return undefined;
    }
    this.#observe(container);

    const rows = Array.from(container.children, (element) => this.#row(element)).filter(
      (row) => row !== undefined,
    );
    const last = this.#rows;
    if (last?.length === rows.length && rows.every((row, index) => row === last[index])) {
      return undefined;
    }
    this.#rows = rows;
    return rows;
  }

  stop(): void {
    this.#observer.disconnect();
  }

  #observe(container: Element): void {
    if (this.#observed === container) {
      return;
    }
    this.#observer.disconnect();
    this.#observed = container;
    this.#observer.observe(container, {
      childList: true,
      subtree: true,
      attributeFilter: ["data-row"],
    });
  }

  #row(element: Element): Row | undefined {
    const raw = element.getAttribute("data-row") ?? "";
    const known = this.#parsed.get(element);
    if (known?.raw === raw) {
      return known.row;
    }
    try {
      const row = parseRow(element.id, raw);
      this.#parsed.set(element, { raw, row });
      return row;
    } catch (error) {
      report(notJson(this.#host, `data-row of #${element.id}`), error);
      return known?.row;
    }
  }
}
