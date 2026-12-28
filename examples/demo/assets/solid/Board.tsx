import { useLive, useServerEvent } from "gizzard";
import { createEffect, createMemo, createSignal, deep, For, onSettled, Show } from "solid-js";

import { createGlide } from "./board/glide";
import { inOrder, placesFor } from "./board/order";
import type { Card, Place } from "./board/order";
import { isElement } from "./dom";
import type { BoardProps, BoardPushes } from "./gizzard.gen";

/** What the visitor moves, and where it would go now. `index` counts the cards that the column shows without it. */
interface Lift {
  readonly ids: ReadonlyArray<string>;
  /** The one under the hand. The others travel with it. */
  readonly held: string;
  readonly by: "pointer" | "keys";
  readonly column: string;
  readonly index: number;
  readonly height: number;
  readonly width: number;
}

interface Item {
  readonly id: string;
  readonly card?: Card;
}

interface Point {
  readonly x: number;
  readonly y: number;
}

type Cursor = BoardPushes["cursor"] & Point & { readonly seen: number };

const isTyping = (target: EventTarget | null): boolean =>
  isElement(target) && target.closest("input, textarea, select") !== null;

export default function Board(props: BoardProps) {
  const live = useLive();
  let root: HTMLDivElement | undefined;

  /**
   * The server's cards, with the visitor's changes on top until the server has answered.
   *
   * A signal and not Solid's `createOptimistic`, whose overlapping actions end together: here each move is confirmed or
   * refused by itself, also while others wait.
   */
  const [waiting, setWaiting] = createSignal<ReadonlyArray<ReadonlyArray<Card>>>([]);
  const cards = createMemo(() => {
    const all = new Map<string, Card>(deep(props.cards).map((card) => [card.id, card]));
    for (const card of waiting().flat()) {
      all.set(card.id, { ...card, comments: all.get(card.id)?.comments ?? 0 });
    }
    return all;
  });

  const [search, setSearch] = createSignal("");
  const [owner, setOwner] = createSignal<string>();
  const [chosen, setChosen] = createSignal<ReadonlySet<string>>(new Set<string>());
  const [lift, setLift] = createSignal<Lift>();
  const [hand, setHand] = createSignal<Point>({ x: 0, y: 0 });
  const [history, setHistory] = createSignal<ReadonlyArray<ReadonlyArray<Place>>>([]);
  const [refuse, setRefuse] = createSignal(false);
  const [notice, setNotice] = createSignal("");
  const [spoken, setSpoken] = createSignal("");
  const [adding, setAdding] = createSignal<string>();
  const [newTitle, setNewTitle] = createSignal("");
  // Opens at the click. The URL and the slot follow when the server has answered.
  const [opened, setOpened] = createSignal(() => props.opened);

  const nameOf = (person: string | null): string =>
    props.people.find(({ id }) => id === person)?.name ?? "Nobody";
  const matches = (card: Card): boolean =>
    card.title.toLowerCase().includes(search().trim().toLowerCase()) &&
    (owner() === undefined || card.owner === owner());

  /**
   * Each column: all its cards and what the search leaves of them, both without the lifted ones, and the `items` to
   * render, with a gap or the lifted card itself where the visitor would put it.
   */
  const columns = createMemo(() => {
    const lifted = lift();
    const all = inOrder([...cards().values()].filter((card) => !lifted?.ids.includes(card.id)));
    const first = cards().get(lifted?.held ?? "");
    return new Map(
      props.columns.map(({ id }) => {
        const full = all.filter((card) => card.column === id);
        const shown = full.filter(matches);
        const items: Array<Item> = shown.map((card) => ({ id: card.id, card }));
        if (lifted?.column === id) {
          const inserted =
            lifted.by === "keys" && first ? { id: first.id, card: first } : { id: "gap" };
          items.splice(lifted.index, 0, inserted);
        }
        return [id, { full, shown, items }];
      }),
    );
  });
  const shownIn = (column: string): ReadonlyArray<Card> => columns().get(column)?.shown ?? [];

  const layout = createMemo(() =>
    [...columns().values()].map(({ items }) => items.map(({ id }) => id).join()).join("|"),
  );
  createGlide(() => root, layout);

  /** Shows the changed cards until the server has answered. By then its own are in the props, or it said no. */
  const save = async (
    changed: ReadonlyArray<Card>,
    answer: Promise<{ readonly ok: boolean }>,
  ): Promise<boolean> => {
    setWaiting((all) => [...all, changed]);
    let refusal = "The server refused, so everything is where it was.";
    let ok = false;
    try {
      ({ ok } = await answer);
    } catch {
      refusal = "No answer from the server, so everything is where it was.";
    }
    setWaiting((all) => all.filter((other) => other !== changed));
    if (!ok) {
      setNotice(refusal);
    }
    return ok;
  };

  const move = (places: ReadonlyArray<Place>, refused = false): Promise<boolean> =>
    save(
      places.flatMap((place) => {
        const card = cards().get(place.id);
        return card ? [{ ...card, ...place }] : [];
      }),
      props.on_place({ places: [...places], refuse: refused }),
    );

  const placeOf = (id: string): ReadonlyArray<Place> => {
    const card = cards().get(id);
    return card ? [{ id, column: card.column, rank: card.rank }] : [];
  };

  const put = async ({ ids, column, index }: Lift): Promise<void> => {
    const { full = [], shown = [] } = columns().get(column) ?? {};
    // Below the card that is over it on the screen, whatever the search hides between them.
    const above = shown[index - 1];
    const below = shown[0];
    const at = above ? full.indexOf(above) + 1 : below ? full.indexOf(below) : full.length;
    const places = placesFor(ids, column, full, at);
    const before = places.flatMap(({ id }) => placeOf(id));
    const moved = move(places, refuse());
    setLift(undefined);
    setChosen(new Set<string>());
    setRefuse(false);
    setNotice("");
    setHistory((all) => [...all.slice(-49), before]);
    if (!(await moved)) {
      setHistory((all) => all.filter((step) => step !== before));
    }
  };

  const undo = (): void => {
    const last = history().at(-1);
    if (last) {
      setHistory((all) => all.slice(0, -1));
      void move(last);
    }
  };

  const open = (id: string | undefined): void => {
    setOpened(id ?? null);
    live.patch(id ? `/board?card=${id}` : "/board");
  };

  const choose = (id: string): void => {
    setChosen((before) => {
      const next = new Set(before);
      if (!next.delete(id)) {
        next.add(id);
      }
      return next;
    });
  };

  /** The card and what is chosen with it, in the order of the board. */
  const withChosen = (id: string): ReadonlyArray<string> =>
    chosen().has(id)
      ? props.columns
          .flatMap((column) => shownIn(column.id))
          .map((card) => card.id)
          .filter((other) => chosen().has(other))
      : [id];

  // Where a point of the screen is on the board. Offsets, unlike rectangles, do not change while cards glide.
  const locate = (at: Point): { column: string; index: number } | undefined => {
    const lists = [...(root?.querySelectorAll<HTMLElement>("[data-column]") ?? [])];
    const list =
      lists.find((element) => at.x < element.getBoundingClientRect().right + 6) ?? lists.at(-1);
    if (!list) {
      return undefined;
    }
    const y = at.y - list.getBoundingClientRect().top;
    const tiles = [...list.querySelectorAll<HTMLElement>("[data-card]")];
    const index = tiles.filter((tile) => tile.offsetTop + tile.offsetHeight / 2 < y).length;
    return { column: list.dataset["column"] ?? "", index };
  };

  /** Tells the others what the pointer is at, in words that fit any window: a card or a column, and a part of it. */
  let told = 0;
  const tell = (at: Point, dropped?: Lift): void => {
    const now = performance.now();
    if (!live.connected() || (!dropped && now - told < 60)) {
      return;
    }
    const target = document
      .elementsFromPoint(at.x, at.y)
      .find((element) => element.closest("[data-column]"));
    const list = target?.closest<HTMLElement>("[data-column]");
    // The others must hear that the hand is empty, also when the mouse is outside the window.
    const column = list?.dataset["column"] ?? dropped?.column;
    if (!column) {
      return;
    }
    told = now;
    const tile = target?.closest<HTMLElement>("[data-card]");
    const box = (tile ?? list)?.getBoundingClientRect();
    void props
      .on_point({
        card: tile?.dataset["card"] ?? null,
        column,
        x: box ? (at.x - box.x) / box.width : 0.5,
        y: box ? (at.y - box.y) / box.height : 0,
        holding: dropped ? [] : [...(lift()?.ids ?? [])],
      })
      // A cursor that got lost is no loss.
      .catch(() => undefined);
  };

  const drag = (down: PointerEvent, id: string): void => {
    if (down.button !== 0 || lift() || !isElement(down.currentTarget)) {
      return;
    }
    const tile = down.currentTarget;
    const box = tile.getBoundingClientRect();
    let last: Point = down;
    let lifted = false;
    let frame = 0;

    const aim = (): void => {
      const at = locate(last);
      if (at) {
        setLift((before) => before && { ...before, ...at });
      }
      setHand({ x: last.x - (down.x - box.x), y: last.y - (down.y - box.y) });
    };
    // Near the edge of the window the page scrolls, also while the hand is still.
    const scroll = (): void => {
      const speed = last.y < 90 ? last.y - 90 : Math.max(0, last.y - innerHeight + 90);
      if (speed !== 0) {
        scrollBy(0, speed / 6);
        aim();
      }
      frame = requestAnimationFrame(scroll);
    };
    const start = (): void => {
      lifted = true;
      const ids = withChosen(id);
      setLift({
        ids,
        held: id,
        by: "pointer",
        column: "",
        index: 0,
        height: box.height,
        width: box.width,
      });
      aim();
      frame = requestAnimationFrame(scroll);
    };
    // A finger that moves at once scrolls the page. One that rests first lifts the card.
    const rest = down.pointerType === "touch" ? setTimeout(start, 220) : undefined;

    const move = (event: PointerEvent): void => {
      if (event.pointerId !== down.pointerId) {
        return;
      }
      last = event;
      if (lifted) {
        aim();
      } else if (Math.hypot(event.x - down.x, event.y - down.y) > 5) {
        if (rest === undefined) {
          start();
        } else {
          end();
        }
      }
    };
    const end = (): void => {
      clearTimeout(rest);
      cancelAnimationFrame(frame);
      removeEventListener("pointermove", move);
      removeEventListener("pointerup", drop);
      removeEventListener("pointercancel", cancel);
      removeEventListener("keydown", escape, true);
      tile.removeEventListener("touchmove", hold);
    };
    const drop = (event: PointerEvent): void => {
      if (event.pointerId !== down.pointerId) {
        return;
      }
      end();
      const target = lift();
      if (lifted && target) {
        void put(target);
        tell(event, target);
      }
    };
    const cancel = (): void => {
      end();
      const before = lift();
      if (before) {
        tell(last, before);
      }
      setLift(undefined);
    };
    const escape = (event: KeyboardEvent): void => {
      if (event.key === "Escape") {
        event.stopPropagation();
        cancel();
      }
    };
    const hold = (event: Event): void => {
      if (lifted) {
        event.preventDefault();
      }
    };
    addEventListener("pointermove", move);
    addEventListener("pointerup", drop);
    addEventListener("pointercancel", cancel);
    addEventListener("keydown", escape, true);
    tile.addEventListener("touchmove", hold, { passive: false });
  };

  // A card that changes its column is a new element, which must get the focus of the old one.
  let wanted: string | undefined;
  const focusOn = (id: string | undefined): void => {
    wanted = id;
    // Only for the change that this key makes. Later ones are other people's.
    requestAnimationFrame(() => {
      wanted = undefined;
    });
    root?.querySelector<HTMLElement>(`[data-card="${CSS.escape(id ?? "")}"]`)?.focus();
  };
  createEffect(
    () => layout(),
    () => {
      if (wanted !== undefined) {
        focusOn(wanted);
        wanted = undefined;
      }
    },
  );

  const say = (lifted: Lift): void => {
    const name = props.columns.find(({ id }) => id === lifted.column)?.name;
    setSpoken(`${name}, place ${lifted.index + 1} of ${shownIn(lifted.column).length + 1}`);
  };

  const onKeyDown = (event: KeyboardEvent, card: Card): void => {
    const lifted = lift();
    const order = props.columns.map(({ id }) => id);
    const here = lifted?.column ?? card.column;
    const at = lifted?.index ?? shownIn(here).findIndex(({ id }) => id === card.id);
    const beside = order[order.indexOf(here) + (event.key === "ArrowLeft" ? -1 : 1)];
    const by = event.key === "ArrowUp" ? -1 : 1;
    const sideways = event.key === "ArrowLeft" || event.key === "ArrowRight";

    if (event.key === " ") {
      if (lifted) {
        void put(lifted);
        setSpoken(`${card.title} is down`);
      } else {
        const next: Lift = {
          ids: [card.id],
          held: card.id,
          by: "keys",
          column: here,
          index: at,
          height: 0,
          width: 0,
        };
        setLift(next);
        setSpoken(`${card.title} is up. Arrows move it, Space puts it down, Escape puts it back.`);
      }
      focusOn(card.id);
    } else if (event.key === "Escape" && lifted) {
      setLift(undefined);
      setSpoken(`${card.title} is back`);
      focusOn(card.id);
    } else if (sideways || event.key === "ArrowUp" || event.key === "ArrowDown") {
      if (lifted) {
        const column = sideways ? (beside ?? here) : here;
        const index = Math.min(shownIn(column).length, Math.max(0, sideways ? at : at + by));
        const next = { ...lifted, column, index };
        setLift(next);
        say(next);
        focusOn(card.id);
      } else {
        const list = shownIn(sideways ? (beside ?? here) : here);
        focusOn((sideways ? (list[at] ?? list.at(-1)) : list[at + by])?.id);
      }
    } else {
      return;
    }
    event.preventDefault();
  };

  // The colleagues. A push says what somebody points at, and the DOM knows where that is here.
  const [cursors, setCursors] = createSignal<ReadonlyMap<string, Cursor>>(new Map());
  useServerEvent<BoardPushes>("cursor", (cursor) => {
    const tile = cursor.card
      ? root?.querySelector(`[data-card="${CSS.escape(cursor.card)}"]`)
      : undefined;
    const list = root?.querySelector(`[data-column="${CSS.escape(cursor.column)}"]`);
    const box = (tile ?? list)?.getBoundingClientRect();
    const board = root?.getBoundingClientRect();
    if (box && board) {
      const x = box.x - board.x + box.width * cursor.x;
      const y = box.y - board.y + box.height * cursor.y;
      setCursors((all) => new Map(all).set(cursor.who, { ...cursor, x, y, seen: Date.now() }));
    }
  });
  const holderOf = createMemo(() => {
    const holders = new Map<string, Cursor>();
    for (const cursor of cursors().values()) {
      for (const id of cursor.holding) {
        holders.set(id, cursor);
      }
    }
    return holders;
  });

  const onKey = (event: KeyboardEvent): void => {
    if (isTyping(event.target)) {
      return;
    }
    if (event.key === "z" && (event.metaKey || event.ctrlKey) && !event.shiftKey) {
      event.preventDefault();
      undo();
    } else if (event.key === "Escape") {
      setChosen(new Set<string>());
      if (opened()) {
        open(undefined);
      }
    }
  };

  onSettled(() => {
    // Whoever has not moved for a while is gone, or reads.
    const timer = setInterval(
      () =>
        setCursors((all) => {
          const recent = [...all].filter(([, { seen }]) => Date.now() - seen < 12_000);
          return recent.length === all.size ? all : new Map(recent);
        }),
      2000,
    );
    addEventListener("keydown", onKey);
    return () => {
      clearInterval(timer);
      removeEventListener("keydown", onKey);
    };
  });

  createEffect(
    () => notice(),
    (text) => {
      const timer = text ? setTimeout(() => setNotice(""), 6000) : undefined;
      return () => clearTimeout(timer);
    },
  );

  const submitNew = (event: SubmitEvent, column: string): void => {
    event.preventDefault();
    const title = newTitle().trim();
    if (title) {
      const last = columns().get(column)?.full.at(-1);
      const id = `c${crypto.randomUUID()}`;
      const rank = (last?.rank ?? 0) + 1;
      const card = { id, title, column, rank, label: "Stage", owner: null, comments: 0 };
      void save([card], props.on_add({ id, title, column, rank }));
      setNewTitle("");
    }
  };

  const Face = (own: { readonly card: Card }) => (
    <>
      <span class="card-title">{own.card.title}</span>
      <span class="card-foot">
        <span class="card-label">{own.card.label}</span>
        <Show when={own.card.comments > 0}>
          <span class="card-comments">
            {own.card.comments} {own.card.comments === 1 ? "comment" : "comments"}
          </span>
        </Show>
        <Show when={own.card.owner}>
          {(person) => (
            <span class={`face face-${person()}`} title={nameOf(person())}>
              {nameOf(person()).slice(0, 1)}
            </span>
          )}
        </Show>
      </span>
    </>
  );

  return (
    <div
      ref={(element) => {
        root = element;
      }}
      class="board"
      data-lifting={lift()?.by}
      data-lab-shown={props.saved + waiting().length}
      data-lab-saved={props.saved}
      onPointerMove={(event) => tell(event)}
    >
      <header class="tour-bar">
        <h1>The Long Quiet on tour</h1>
        <input
          type="search"
          class="input input-sm"
          placeholder="Search"
          aria-label="Search"
          value={search()}
          onInput={(event) => setSearch(event.currentTarget.value)}
        />
        <div class="faces" role="group" aria-label="Show the cards of one person">
          <For each={props.people}>
            {(person) => (
              <button
                type="button"
                class={`face face-${person.id}`}
                aria-pressed={owner() === person.id ? "true" : "false"}
                aria-label={person.name}
                title={person.name}
                onClick={() => setOwner((id) => (id === person.id ? undefined : person.id))}
              >
                {person.name.slice(0, 1)}
              </button>
            )}
          </For>
        </div>
        <button
          type="button"
          class="btn btn-sm"
          disabled={history().length === 0}
          onClick={() => undo()}
        >
          Undo
        </button>
        <label class="tour-refuse" title="The server says no to the next card that you move.">
          <input
            type="checkbox"
            class="toggle toggle-sm"
            checked={refuse()}
            onChange={(event) => setRefuse(event.currentTarget.checked)}
          />
          Refuse my next move
        </label>
        <Show when={chosen().size > 0}>
          <span class="tour-chosen">{chosen().size} chosen: drag one, and all come along</span>
        </Show>
      </header>

      <div class="columns">
        <For each={props.columns}>
          {(column) => (
            <section class="column" aria-label={column.name}>
              <h2>
                {column.name} <span>{shownIn(column.id).length}</span>
              </h2>
              <ul data-column={column.id}>
                <For each={columns().get(column.id)?.items} keyed={(item) => item.id}>
                  {(item) => (
                    <Show
                      when={item().card}
                      fallback={
                        <li
                          class="gap"
                          style={{ height: `${lift()?.height ?? 0}px` }}
                          aria-hidden="true"
                        />
                      }
                    >
                      {(card) => (
                        <li>
                          <button
                            type="button"
                            class={["card-item", `label-${card().label}`]}
                            data-card={card().id}
                            data-chosen={chosen().has(card().id) ? "" : undefined}
                            data-lifted={lift()?.ids.includes(card().id) ? "" : undefined}
                            data-open={opened() === card().id ? "" : undefined}
                            data-held={holderOf().get(card().id)?.color}
                            onPointerDown={(event) => drag(event, card().id)}
                            onKeyDown={(event) => onKeyDown(event, card())}
                            onClick={(event) => {
                              if (event.shiftKey || event.metaKey || event.ctrlKey) {
                                choose(card().id);
                              } else {
                                open(card().id);
                              }
                            }}
                          >
                            <Face card={card()} />
                          </button>
                        </li>
                      )}
                    </Show>
                  )}
                </For>
              </ul>
              <Show
                when={adding() === column.id}
                fallback={
                  <button type="button" class="column-add" onClick={() => setAdding(column.id)}>
                    Add a card
                  </button>
                }
              >
                <form
                  class="column-form"
                  onSubmit={(event) => submitNew(event, column.id)}
                  onKeyDown={(event) => {
                    if (event.key === "Escape") {
                      setAdding(undefined);
                    }
                  }}
                >
                  <input
                    ref={(element) => requestAnimationFrame(() => element.focus())}
                    class="input input-sm"
                    aria-label={`New card in ${column.name}`}
                    maxlength="120"
                    value={newTitle()}
                    onInput={(event) => setNewTitle(event.currentTarget.value)}
                    onBlur={() => {
                      if (!newTitle().trim()) {
                        setAdding(undefined);
                      }
                    }}
                  />
                  <button class="btn btn-sm">Add</button>
                </form>
              </Show>
            </section>
          )}
        </For>
      </div>

      <For each={[...cursors().keys()]}>
        {(who) => (
          <Show when={cursors().get(who)}>
            {(cursor) => (
              <div
                class={`cursor cursor-${cursor().color}`}
                aria-hidden="true"
                style={{
                  translate: `${cursor().x}px ${cursor().y}px`,
                  "transition-duration": `${cursor().ms}ms`,
                }}
              >
                <svg viewBox="0 0 16 20" width="16" height="20">
                  <path d="M1 1v15l4.2-3.6 2.7 6 2.8-1.2-2.7-5.9H14z" />
                </svg>
                <span>{cursor().name}</span>
                <Show when={cards().get(cursor().holding[0] ?? "")}>
                  {(card) => (
                    <div
                      class={`card-item carried label-${card().label}`}
                      data-hand={cursor().holding.join(" ")}
                    >
                      <Face card={card()} />
                    </div>
                  )}
                </Show>
              </div>
            )}
          </Show>
        )}
      </For>

      <Show when={lift()?.by === "pointer" ? cards().get(lift()?.held ?? "") : undefined}>
        {(card) => (
          <div
            class={`card-item in-hand label-${card().label}`}
            data-hand={lift()?.ids.join(" ")}
            data-many={(lift()?.ids.length ?? 0) > 1 ? lift()?.ids.length : undefined}
            style={{ translate: `${hand().x}px ${hand().y}px`, width: `${lift()?.width ?? 0}px` }}
          >
            <Face card={card()} />
          </div>
        )}
      </Show>

      <aside
        class="sheet"
        data-open={opened() ? "" : undefined}
        inert={!opened()}
        aria-label="Card"
      >
        <button
          type="button"
          class="sheet-close"
          aria-label="Close"
          onClick={() => open(undefined)}
        >
          ×
        </button>
        {/* The title is here at once. LiveView's part comes with the answer. */}
        <Show when={opened() && opened() !== props.opened}>
          <p class="sheet-wait">{cards().get(opened() ?? "")?.title}</p>
        </Show>
        <div hidden={opened() !== props.opened}>{props.details}</div>
      </aside>

      <p class="notice" role="status" data-shown={notice() ? "" : undefined}>
        {notice()}
      </p>
      <p class="sr-only" aria-live="assertive">
        {spoken()}
      </p>
    </div>
  );
}
