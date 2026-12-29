// An island's slots. LiveView renders a slot into a node of its own, which it teleports into the host and keeps
// patching. The component places one `<gz-slot>` element, and the runtime moves LiveView's node in and out of it.
// LiveView's node is never left out of the document, because LiveView finds it by its id: an update of a node that
// it cannot find makes a second copy. The target of the teleport is the node's parent, so LiveView leaves the node
// where it is: `Gizzard.Island.portal_target/2`.
import type { JSX } from "@solidjs/web";
import { onCleanup } from "solid-js";

import { slotTwice } from "./diagnostics.js";
import { partId } from "./host.js";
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
  // What the slot shows: LiveView's node, or a copy of it.
  #node: Element | undefined;
  // How many places in the component hold the element.
  #places = 0;
  // Tells when LiveView puts its node in the host or takes it out of the element. By then the patch is over, so a
  // template that is still there means that the server has not taken the slot away.
  readonly #observer = new MutationObserver(() => {
    if (this.#host.isConnected) {
      this.place();
    }
  });

  /** `name` is the slot's name on the server and `prop` the name of its prop. */
  constructor(host: HTMLElement, prop: string, name: string) {
    this.#host = host;
    this.#prop = prop;
    this.#name = name;
    this.#portal = partId(host, name);
    this.#observer.observe(host, { childList: true });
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
    const node = document.getElementById(this.#nodeId()) ?? this.#fromTemplate();
    if (this.#node !== node) {
      this.#node?.remove();
      this.#node = node;
    }
    if (node === undefined) {
      return;
    }
    // The server put it in an element that the component has not claimed yet: hydration waits for the chunk of a
    // `lazy` part.
    if (
      this.#element === undefined &&
      this.#host.querySelector(":scope > [data-root]")?.contains(node)
    ) {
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

  // What to show when the document has no node of LiveView's. Without a template, the server has taken the slot
  // away, and there is nothing to show.
  #fromTemplate(): Element | undefined {
    const template = document.querySelector<HTMLTemplateElement>(
      `template[id="${CSS.escape(this.#portal)}"]`,
    );
    if (template === null) {
      return undefined;
    }
    if (this.#node === undefined) {
      // Before the join LiveView has not teleported anything. A copy of the template's node, with the same id,
      // shows the slot of the dead render, and LiveView adopts it.
      return document.importNode(template.content, true).firstElementChild ?? undefined;
    }
    // LiveView removes its nodes when a LiveView ends: a link is being followed, or the parent of a nested one is
    // offline. It also does when the server takes the slot from an island in a locked form. The page still shows
    // the island, so it shows the node too. Without its id, because the next page can have an island with the same
    // id, and LiveView would adopt this node for it.
    this.#node.removeAttribute("id");
    return this.#node;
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
    this.#observer.observe(element, { childList: true });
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
