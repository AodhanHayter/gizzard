import { createContext, useContext } from "solid-js";

/** What an island can learn about the LiveView it lives in. */
export interface Live {
  /** The `<solid-island>` element. */
  readonly el: HTMLElement;
  /** Whether the island's LiveView is connected. Reactive. */
  readonly connected: () => boolean;
}

export const LiveContext = createContext<Live>();

/** The current island's link to its LiveView. Throws outside an island. */
export function useLive(): Live {
  return useContext(LiveContext);
}
