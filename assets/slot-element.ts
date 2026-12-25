// The element that a slot prop is. The server build and the browser build both make it here, so that their
// hydration keys match. Written without JSX, so that the package compiles with `tsc` alone.
import { createComponent, dynamic } from "@solidjs/web";
import type { JSX } from "@solidjs/web";

const SlotElement = dynamic(() => "gz-slot", { static: true });

/** `name` is the slot's name on the server: `inner_block` for the default one. */
export const createSlotElement = (name: string): JSX.Element =>
  createComponent(SlotElement, { "data-slot": name });
