// An island's slots. LiveView renders a slot into a node of its own, which it teleports into the host and keeps
// patching. The component places one `<gz-slot>` element, and the runtime moves LiveView's node in and out of it.
// LiveView's node is never left out of the document, because LiveView finds it by its id: an update of a node that
// it cannot find makes a second copy.
import type { JSX } from "@solidjs/web";
import { onCleanup } from "solid-js";

import { slotTwice } from "./diagnostics.js";
import { describeHost } from "./report.js";
import { createSlotElement } from "./slot-element.js";

const owners = new WeakMap<Element, IslandSlot>();

// The browser build makes an element; the server build's is a string of HTML.
function isElement(value: JSX.Element): value is HTMLElement {
  return typeof value === "object" && value !== null && "nodeType" in value;
}

export class IslandSlot {
  readonly #host: HTMLElement;
  readonly #prop: string;
  readonly #name: string;
  // The id of the `<template>` that the slot's `<.portal>` renders.
  readonly #portal: string;
  #element: HTMLElement | undefined;
  // How many places in the component hold the element.
  #places = 0;

  /** `name` is the slot's name on the server and `prop` the name of its prop. */
  constructor(host: HTMLElement, prop: string, name: string) {
    this.#host = host;
    this.#prop = prop;
    this.#name = name;
    this.#portal = `${host.id}-${name}`;
  }

  /**
   * The prop's value. Solid calls it where the component places the slot, and each call gives the same element.
   */
  readonly value = (): HTMLElement => {
    const element = this.#element ?? this.#create();
    this.#places += 1;
    onCleanup(() => {
      this.#places -= 1;
    });
    // Later, when what the same update takes away is gone.
    queueMicrotask(() => {
      if (this.#places > 1) {
        console.error(slotTwice(describeHost(this.#host), this.#prop));
      }
    });
    return element;
  };

  /** Puts LiveView's node in the element if the component shows it, and out of sight if not. */
  place(): void {
    const node = document.getElementById(this.#nodeId()) ?? this.#copy();
    if (node === null) {
      return;
    }
    const home = this.#element?.isConnected === true ? this.#element : this.#park();
    if (node.parentNode !== home) {
      home.append(node);
    }
  }

  /** Takes LiveView's node out of what is about to be removed, while the island itself stays. */
  keep(node: Element | null = document.getElementById(this.#nodeId())): void {
    if (node !== null && this.#host.isConnected) {
      this.#park().append(node);
    }
  }

  #nodeId(): string {
    return `_lv_portal_wrap_${this.#portal}`;
  }

  // Before the join LiveView has not teleported anything. A copy of the template's node, with the same id, shows
  // the slot of the dead render, and LiveView adopts it.
  #copy(): Element | null {
    const template = document.querySelector<HTMLTemplateElement>(
      `template[id="${CSS.escape(this.#portal)}"]`,
    );
    return template && document.importNode(template.content, true).firstElementChild;
  }

  #park(): HTMLElement {
    let park = this.#host.querySelector<HTMLElement>(":scope > [data-park]");
    if (park === null) {
      park = document.createElement("div");
      park.hidden = true;
      park.dataset["park"] = "";
      this.#host.append(park);
    }
    return park;
  }

  #create(): HTMLElement {
    const element = createSlotElement(this.#name);
    if (!isElement(element)) {
      throw new TypeError("a slot's element is made by the browser build");
    }
    owners.set(element, this);
    this.#element = element;
    return element;
  }
}

/** Defines `<gz-slot>`. */
export function defineSlot(): void {
  customElements.define(
    "gz-slot",
    class extends HTMLElement {
      connectedCallback(): void {
        owners.get(this)?.place();
      }

      // A move keeps the node inside, so there is nothing to do.
      connectedMoveCallback(): void {}

      // Runs inside the DOM call that removed it, so that LiveView never sees its node out of the document.
      disconnectedCallback(): void {
        if (!this.isConnected) {
          owners.get(this)?.keep(this.firstElementChild);
        }
      }
    },
  );
}
