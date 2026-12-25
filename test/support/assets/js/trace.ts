// What happened, in order, on the /order page. The ordering tests read it.
export interface Mark {
  what: string;
  /** `performance.now()` when it happened. */
  at: number;
}

declare global {
  interface Window {
    trace?: Array<Mark>;
  }
}

export function mark(what: string): void {
  window.trace = [...(window.trace ?? []), { what, at: performance.now() }];
}
