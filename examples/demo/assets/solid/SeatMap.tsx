import {
  createEffect,
  createMemo,
  createProjection,
  createSignal,
  deep,
  For,
  Show,
} from "solid-js";

import { isElement } from "./dom";
import type { SeatMapProps } from "./gizzard.gen";
import { createCamera } from "./seats/camera";
import { neighbour, rowsOf } from "./seats/seats";
import type { Seat } from "./seats/seats";
import SeatView from "./seats/SeatView";

interface Click {
  readonly id: string;
  readonly holds: boolean;
}

const WIDTH = 1120;
const HEIGHT = 700;
// From this zoom on, the seats are large enough for their numbers.
const NUMBERS_FROM = 3;

const clock = (seconds: number): string =>
  `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;

export default function SeatMap(props: SeatMapProps) {
  const rows = createMemo(() => rowsOf(deep(props.sections)));
  const seats = createMemo(() => rows().flat());
  const byId = createMemo(() => new Map(seats().map((seat) => [seat.id, seat])));
  const camera = createCamera(WIDTH, HEIGHT);

  // What the server says, seat by seat, so that a change redraws one seat of 2,000.
  const taken = createProjection<Record<string, "held" | "sold">>((draft) => {
    const next = new Map(
      deep(props.taken).map((row) => [row.id, row.sold ? "sold" : "held"] as const),
    );
    for (const id of Object.keys(draft)) {
      if (!next.has(id)) {
        delete draft[id];
      }
    }
    for (const [id, state] of next) {
      draft[id] = state;
    }
  }, {});

  // What this buyer has: the server's answer, with the clicks on top that it has not answered yet. Each click is settled by
  // itself, also while others wait.
  const [waiting, setWaiting] = createSignal<ReadonlyArray<Click>>([]);
  const mine = createMemo(() => {
    const ids = new Set(props.mine);
    for (const { id, holds } of waiting()) {
      if (holds) {
        ids.add(id);
      } else {
        ids.delete(id);
      }
    }
    return [...ids];
  });
  const confirmed = createMemo(() => new Set(props.mine));
  const chosen = createMemo(() => new Set(mine()));
  // In the order of the hall, so that it does not jump when the server answers with its own.
  const basket = createMemo(() => seats().filter((seat) => chosen().has(seat.id)));
  const total = createMemo(() => basket().reduce((sum, seat) => sum + seat.price, 0));

  const stateOf = (id: string): "free" | "held" | "sold" | "mine" => {
    if (chosen().has(id)) {
      return "mine";
    }
    // Given back, and the server has not said so yet.
    return confirmed().has(id) ? "free" : (taken[id] ?? "free");
  };

  const [pointed, setPointed] = createSignal<Seat>();
  const [cursor, setCursor] = createSignal<Seat>();
  const [only, setOnly] = createSignal<string>();
  const [notice, setNotice] = createSignal("");
  const [rival, setRival] = createSignal(false);
  const [party, setParty] = createSignal(2);
  // The middle of the stalls, until there is a reason to look from elsewhere.
  const opening = createMemo(() => rows()[7]?.[24]);
  const viewed = createMemo(() => pointed() ?? cursor() ?? basket().at(-1) ?? opening());

  /** Shows the click until the server has answered. By then its answer is in the props. */
  const settle = async (seat: Seat, holds: boolean, answer: Promise<boolean>): Promise<void> => {
    const click = { id: seat.id, holds };
    setWaiting((all) => [...all, click]);
    let text: string;
    try {
      text = (await answer) ? "" : `Somebody was faster. ${seat.name} is taken.`;
    } catch {
      text = "No answer from the box office. Your basket is as it was.";
    }
    setWaiting((all) => all.filter((other) => other !== click));
    setNotice(text);
  };
  const hold = async (seat: Seat, beaten: boolean): Promise<boolean> => {
    const reply = await props.on_hold({ seats: [seat.id], rival: beaten });
    return reply.taken.length === 0;
  };
  const release = async (seat: Seat): Promise<boolean> => {
    await props.on_release({ seats: [seat.id] });
    return true;
  };

  const toggle = (seat: Seat): void => {
    const state = stateOf(seat.id);
    if (state === "mine") {
      void settle(seat, false, release(seat));
    } else if (state === "free" && mine().length >= props.max_seats) {
      setNotice(`You can hold ${props.max_seats} seats. Give one back first.`);
    } else if (state === "free") {
      void settle(seat, true, hold(seat, rival()));
      setRival(false);
    }
  };

  const findBest = async (): Promise<void> => {
    try {
      const reply = await props.on_best({ count: party() });
      const found = reply.seats.flatMap((id) => byId().get(id) ?? []);
      const middle = found[Math.floor(found.length / 2)];
      setNotice(middle ? "" : `There are no ${party()} free seats side by side.`);
      if (middle) {
        camera.flyToPoint(middle, 4);
      }
    } catch {
      setNotice("No answer from the box office. Your basket is as it was.");
    }
  };

  const seatAt = (event: Event): Seat | undefined =>
    byId().get(isElement(event.target) ? (event.target.getAttribute("data-seat") ?? "") : "");

  const onKeyDown = (event: KeyboardEvent): void => {
    const from = cursor() ?? viewed();
    if (!from) {
      return;
    }
    if (event.key.startsWith("Arrow")) {
      const next = cursor() ? (neighbour(rows(), from, event.key) ?? from) : from;
      setCursor(next);
      setPointed(undefined);
      if (camera.view().scale > 1) {
        camera.flyToPoint(next, camera.view().scale);
      }
    } else if (event.key === "Enter" || event.key === " ") {
      toggle(from);
    } else if (event.key === "+" || event.key === "=") {
      camera.flyToPoint(from, camera.view().scale * 1.6);
    } else if (event.key === "-") {
      camera.zoomBy(1 / 1.6);
    } else {
      return;
    }
    event.preventDefault();
  };

  createEffect(
    () => notice(),
    (text) => {
      const timer = text ? setTimeout(() => setNotice(""), 6000) : undefined;
      return () => clearTimeout(timer);
    },
  );

  // The numbers of the seats that are on the screen, once they can be read.
  const numbered = createMemo(() => {
    const { x, y, scale } = camera.view();
    if (scale < NUMBERS_FROM) {
      return [];
    }
    // The element is wider or higher than its viewBox, so it shows a little more on two sides.
    const visible = (at: number, offset: number, size: number): boolean =>
      at * scale + offset > size * -0.3 && at * scale + offset < size * 1.3;
    return seats().filter((seat) => visible(seat.x, x, WIDTH) && visible(seat.y, y, HEIGHT));
  });

  // The server says how long the hold runs, and the browser counts.
  const [left, setLeft] = createSignal<number | null>(() => props.seconds_left);
  createEffect(
    () => props.seconds_left,
    (seconds) => {
      if (seconds === null) {
        return undefined;
      }
      const end = Date.now() + seconds * 1000;
      const timer = setInterval(
        () => setLeft(Math.max(0, Math.round((end - Date.now()) / 1000))),
        250,
      );
      return () => clearInterval(timer);
    },
  );

  return (
    <>
      <div class="hall-map" data-moving={camera.moving() ? "" : undefined}>
        <svg
          ref={camera.ref}
          viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
          class="hall-svg"
          data-only={only()}
          tabindex="0"
          role="listbox"
          aria-multiselectable="true"
          aria-label="Seat map. Arrow keys move between seats, Enter holds or gives back, plus and minus zoom."
          aria-activedescendant={cursor() ? "seat-cursor" : undefined}
          onKeyDown={onKeyDown}
          onClick={(event) => {
            const seat = seatAt(event);
            if (seat && !camera.wasDragged()) {
              setCursor(undefined);
              toggle(seat);
            }
          }}
          onPointerOver={(event) => {
            const seat = seatAt(event);
            if (seat && !camera.moving()) {
              setPointed(seat);
            }
          }}
          onPointerLeave={() => setPointed(undefined)}
        >
          <g
            transform={`translate(${camera.view().x} ${camera.view().y}) scale(${camera.view().scale})`}
          >
            <path class="stage" d="M440 28h240l-22 96q-98 26-196 0z" />
            <text class="stage-name" x="560" y="86">
              Stage
            </text>
            <For each={seats()}>
              {(seat) => (
                <circle
                  class={`seat seat-${seat.section}`}
                  data-seat={seat.id}
                  data-state={stateOf(seat.id)}
                  cx={seat.x}
                  cy={seat.y}
                  r="4.4"
                />
              )}
            </For>
            <For each={numbered()}>
              {(seat) => (
                <text class="seat-number" x={seat.x} y={seat.y + 1.3}>
                  {seat.number}
                </text>
              )}
            </For>
            <Show when={cursor() ?? pointed()}>
              {(seat) => (
                <g
                  id="seat-cursor"
                  role="option"
                  aria-selected={chosen().has(seat().id) ? "true" : "false"}
                  aria-label={`${seat().name}, $${seat().price}, ${stateOf(seat().id)}`}
                >
                  <circle class="seat-cursor" cx={seat().x} cy={seat().y} r="6.6" />
                </g>
              )}
            </Show>
          </g>
        </svg>

        <div class="hall-legend" role="group" aria-label="Show one price">
          <For each={props.sections}>
            {(section) => (
              <button
                type="button"
                aria-pressed={only() === section.id ? "true" : "false"}
                onClick={() => setOnly((id) => (id === section.id ? undefined : section.id))}
              >
                <i class={`dot-${section.id}`} />
                {section.name} <b>${section.price}</b>
              </button>
            )}
          </For>
        </div>
        <div class="hall-zoom">
          <button type="button" aria-label="Zoom in" onClick={() => camera.zoomBy(1.6)}>
            +
          </button>
          <button type="button" aria-label="Zoom out" onClick={() => camera.zoomBy(1 / 1.6)}>
            −
          </button>
          <button type="button" onClick={() => camera.showAll()}>
            All
          </button>
        </div>
        <p class="hall-notice" role="status" data-shown={notice() ? "" : undefined}>
          {notice()}
        </p>
      </div>

      <aside class="hall-panel">
        <header class="concert">
          <h1>The Long Quiet</h1>
          <p>Nightjar Quintet, Saturday 13 March, 20:00</p>
        </header>

        <Show when={viewed()}>
          {(seat) => (
            <figure class="from-seat">
              <SeatView seat={seat()} />
              <figcaption>
                <span>{seat().name}</span> <b>${seat().price}</b>
              </figcaption>
            </figure>
          )}
        </Show>

        <div class="best">
          <div class="join" role="group" aria-label="How many seats together">
            <For each={[1, 2, 3, 4, 5, 6]}>
              {(count) => (
                <button
                  type="button"
                  class={["btn btn-sm join-item", { "btn-active": party() === count }]}
                  aria-pressed={party() === count ? "true" : "false"}
                  onClick={() => setParty(count)}
                >
                  {count}
                </button>
              )}
            </For>
          </div>
          <button type="button" class="btn btn-sm" onClick={() => void findBest()}>
            Best together
          </button>
        </div>

        <section
          aria-label="Your seats"
          data-lab-shown={mine().join(" ")}
          data-lab-saved={props.mine.join(" ")}
        >
          <Show
            when={basket().length > 0}
            fallback={<p class="hall-hint">Click a seat to hold it for five minutes.</p>}
          >
            <ul class="basket">
              <For each={basket()} keyed={(seat) => seat.id}>
                {(seat) => (
                  <li
                    data-waiting={confirmed().has(seat().id) ? undefined : ""}
                    onPointerEnter={() => setPointed(seat())}
                    onPointerLeave={() => setPointed(undefined)}
                  >
                    <span>{seat().name}</span>
                    <span class="basket-price">${seat().price}</span>
                    <button
                      type="button"
                      aria-label={`Give back ${seat().name}`}
                      onClick={() => void settle(seat(), false, release(seat()))}
                    >
                      ×
                    </button>
                  </li>
                )}
              </For>
            </ul>
            <p class="basket-total">
              <span>
                Total
                <Show when={left() !== null}>
                  <small> held for {clock(left() ?? 0)}</small>
                </Show>
              </span>
              <span>${total()}</span>
            </p>
          </Show>
        </section>

        <label class="rival">
          <input
            type="checkbox"
            class="toggle toggle-sm"
            checked={rival()}
            onChange={(event) => setRival(event.currentTarget.checked)}
          />
          <span>
            Beat me to the next seat
            <small>Another buyer takes the next seat that you click, just before you.</small>
          </span>
        </label>

        {props.checkout}
      </aside>
    </>
  );
}
