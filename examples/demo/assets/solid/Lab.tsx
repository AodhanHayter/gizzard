import { Link, useLive } from "gizzard";
import type { LiveSocket } from "phoenix_live_view";
import { createEffect, createSignal, For, onSettled } from "solid-js";

import type { LabProps } from "./gizzard.gen";
import { isElement } from "./dom";

declare global {
  interface Window {
    // js/app.js sets it.
    liveSocket: LiveSocket;
  }
}

// Of a round trip.
const DELAYS = [0, 150, 400] as const;

/**
 * Runs what it is given later, and never in another order. LiveView's `enableLatencySim` does not keep the order when
 * the delay gets shorter, and LiveView then applies a change to a page that it does not fit.
 */
const delayed = (milliseconds: () => number) => {
  const waiting: Array<() => void> = [];
  const next = (): void => waiting.shift()?.();
  return {
    run: (work: () => void): void => {
      waiting.push(work);
      if (milliseconds() === 0 && waiting.length === 1) {
        next();
      } else {
        setTimeout(next, milliseconds());
      }
    },
    finish: (): void => {
      while (waiting.length > 0) {
        next();
      }
    },
  };
};

const bytes = (count: number): string =>
  count < 1000 ? `${count} B` : `${(count / 1000).toFixed(1)} kB`;
const milliseconds = (time: number | undefined): string =>
  time === undefined ? "–" : `${Math.max(1, Math.round(time))} ms`;

type Frame = string | ArrayBuffer;

const isText = (data: Frame): data is string => typeof data === "string";
const size = (data: Frame): number =>
  isText(data) ? new TextEncoder().encode(data).length : data.byteLength;

// Phoenix does not declare it. While the socket polls it is no WebSocket.
interface Connected {
  readonly conn: WebSocket;
}
const isConnected = (socket: object): socket is Connected =>
  "conn" in socket &&
  typeof socket.conn === "object" &&
  socket.conn !== null &&
  "binaryType" in socket.conn;

/** Measures the page it is on, whichever version that is: it looks only at the DOM and at the socket. */
export default function Lab(props: LabProps) {
  const live = useLive();
  const [delay, setDelay] = createSignal<number>(0);
  const [shown, setShown] = createSignal<number>();
  const [saved, setSaved] = createSignal<number>();
  const [sent, setSent] = createSignal(0);
  const [received, setReceived] = createSignal(0);

  onSettled(() => {
    // From the end of a click or a drag to the change of these two attributes, which a page keeps up to date: what it
    // shows of the visitor's work, and what the server has said about it.
    let began: number | undefined;
    const measured = { "data-lab-shown": setShown, "data-lab-saved": setSaved } as const;
    const open = new Set<string>();
    const onAct = (event: MouseEvent): void => {
      // A `click` follows the `pointerup` of the same finger.
      const same = began !== undefined && event.timeStamp - began < 100;
      if (!same && isElement(event.target) && event.target.closest("[data-lab-area]")) {
        began = event.timeStamp;
        for (const name of Object.keys(measured)) {
          open.add(name);
        }
        setSent(0);
        setReceived(0);
      }
    };
    document.addEventListener("pointerup", onAct, true);
    document.addEventListener("click", onAct, true);
    const observer = new MutationObserver((changes) => {
      for (const [name, set] of Object.entries(measured)) {
        const changed = changes.some(({ attributeName }) => attributeName === name);
        if (began !== undefined && changed && open.delete(name)) {
          set(performance.now() - began);
        }
      }
    });
    observer.observe(document.body, { subtree: true, attributeFilter: Object.keys(measured) });

    return () => {
      document.removeEventListener("pointerup", onAct, true);
      document.removeEventListener("click", onAct, true);
      observer.disconnect();
    };
  });

  // Each connection is a new WebSocket. Before the first one there is no `window.liveSocket` either.
  createEffect(
    () => live.connected(),
    (connected) => {
      if (!connected) {
        return undefined;
      }
      const { socket } = window.liveSocket;
      if (!isConnected(socket)) {
        return undefined;
      }
      const { conn } = socket;
      const send = conn.send.bind(conn);
      const receive: ((event: MessageEvent<Frame>) => void) | undefined =
        conn.onmessage?.bind(conn);
      const up = delayed(() => delay() / 2);
      const down = delayed(() => delay() / 2);
      conn.send = (data: Frame) => {
        setSent((count) => count + size(data));
        up.run(() => send(data));
      };
      conn.onmessage = (event: MessageEvent<Frame>) => {
        setReceived((count) => count + size(event.data));
        down.run(() => receive?.(event));
      };
      return () => {
        up.finish();
        down.finish();
        conn.send = send;
        conn.onmessage = receive ?? null;
      };
    },
  );

  return (
    <div class="lab">
      <div class="lab-group" role="group" aria-label="Version">
        <Link patch={props.path} aria-current={props.version === "gizzard" ? "true" : undefined}>
          Gizzard
        </Link>
        <Link
          patch={`${props.path}?version=liveview`}
          aria-current={props.version === "liveview" ? "true" : undefined}
        >
          LiveView only
        </Link>
      </div>
      <div class="lab-group" role="group" aria-label="Added delay">
        <span>Added delay</span>
        <For each={DELAYS}>
          {(time) => (
            <button
              type="button"
              aria-pressed={delay() === time ? "true" : "false"}
              onClick={() => setDelay(time)}
            >
              {time === 0 ? "None" : `${time} ms`}
            </button>
          )}
        </For>
      </div>
      <dl class="lab-numbers">
        <div>
          <dt>Click to result</dt>
          <dd id="lab-shown">{milliseconds(shown())}</dd>
        </div>
        <div>
          <dt>Server agreed</dt>
          <dd id="lab-saved">{milliseconds(saved())}</dd>
        </div>
        <div>
          <dt>Sent, received since the click</dt>
          <dd>
            {bytes(sent())}, {bytes(received())}
          </dd>
        </div>
      </dl>
      <details class="lab-about">
        <summary>What is compared?</summary>
        <div>{props.children}</div>
      </details>
    </div>
  );
}
