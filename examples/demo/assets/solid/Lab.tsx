import { Link, useLive } from "gizzard";
import type { LiveSocket } from "phoenix_live_view";
import { createEffect, createSignal, For, onSettled, Show } from "solid-js";

import type { LabProps } from "./gizzard.gen";
import { isElement } from "./seats/seats";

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
    // From a click to the first change of the part of the page that it is about, and to the server's answer in it.
    let clicked: number | undefined;
    let waiting: number | undefined;
    const onClick = (event: MouseEvent): void => {
      if (isElement(event.target) && event.target.closest(".hall-body")) {
        clicked = event.timeStamp;
        waiting = event.timeStamp;
        setSent(0);
        setReceived(0);
      }
    };
    document.addEventListener("click", onClick, true);
    const observer = new MutationObserver((changes) => {
      const about = changes.filter(({ target }) => {
        const element = isElement(target) ? target : target.parentElement;
        // The countdown in `<small>` changes by itself.
        return element?.closest("[data-lab-result]") && !element.closest("small");
      });
      if (clicked !== undefined && about.length > 0) {
        setShown(performance.now() - clicked);
        clicked = undefined;
      }
      if (
        waiting !== undefined &&
        about.some(({ attributeName }) => attributeName === "data-lab-saved")
      ) {
        setSaved(performance.now() - waiting);
        waiting = undefined;
      }
    });
    observer.observe(document.body, {
      subtree: true,
      childList: true,
      characterData: true,
      attributeFilter: ["data-lab-saved"],
    });

    return () => {
      document.removeEventListener("click", onClick, true);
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
          <dt>Click to basket</dt>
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
        <Show
          when={props.version === "gizzard"}
          fallback={
            <p>
              This version is plain LiveView: a stream of seats, clicks that show at once with
              phx-click-loading, and no JavaScript of its own. Zooming asks the server, and hovering
              can only show a title.
            </p>
          }
        >
          <p>
            This version is one Solid island. The server side is the same. You can build all of it
            in plain LiveView with JavaScript hooks: Gizzard saves you from writing the state, the
            undo, the types and the server rendering between the two.
          </p>
        </Show>
      </details>
    </div>
  );
}
