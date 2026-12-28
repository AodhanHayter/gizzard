import { useServerEvent } from "gizzard";
import { createEffect, createMemo, createSignal, deep, For, onSettled, Show } from "solid-js";

import { at, heatOf, paintClock, paintHeat, paintLine, paintMemory } from "./beam/paint";
import type { Colors, Painter, Range } from "./beam/paint";
import { LOAD, MEMORY, PROCESSES, QUEUE, Recording } from "./beam/recording";
import type { TopRow } from "./beam/recording";
import { createGlide } from "./board/glide";
import type { BeamProps, BeamPushes } from "./gizzard.gen";

const SECOND = 20;
const LOADS = [
  ["processes", "Start 10,000 processes"],
  ["work", "Fill the schedulers"],
  ["memory", "Take 100 MB"],
] as const;
const MEMORY_KINDS = ["Processes", "Binaries", "ETS", "The rest"] as const;
const SORTS = [
  ["work", "Work/s"],
  ["memory", "Memory"],
  ["queue", "Queue"],
] as const;
type Sort = (typeof SORTS)[number][0];

const whole = new Intl.NumberFormat("en-GB", { maximumFractionDigits: 0 });
const megabytes = (kilobytes: number): string =>
  Number.isNaN(kilobytes) ? "–" : `${(kilobytes / 1024).toFixed(1)} MB`;
const count = (value: number): string => (Number.isNaN(value) ? "–" : whole.format(value));

/** The colours of the stylesheet, which follow the theme. */
function readColors(element: Element): Colors {
  const style = getComputedStyle(element);
  const read = (name: string): string => style.getPropertyValue(name).trim();
  const triple = (name: string): readonly [number, number, number] => {
    const [red = 0, green = 0, blue = 0] = read(name).split(" ").map(Number);
    return [red, green, blue];
  };
  return {
    line: read("--line"),
    fill: read("--under"),
    quiet: read("--faint"),
    cursor: read("--ink"),
    heat: heatOf(["--heat-0", "--heat-1", "--heat-2", "--heat-3"].map(triple)),
    memory: ["--memory-0", "--memory-1", "--memory-2", "--memory-3"].map(read),
  };
}

export default function Beam(props: BeamProps) {
  let root: HTMLDivElement | undefined;
  let traces: HTMLDivElement | undefined;
  let table: HTMLDivElement | undefined;
  const recording = createMemo(() => new Recording(props.facts.schedulers));

  // Where the screen is in time. Following is the normal state: the end moves with the newest sample.
  const [following, setFollowing] = createSignal(true);
  const [span, setSpan] = createSignal(30 * SECOND);
  let range: Range = { end: 0, span: 30 * SECOND };
  // The sample under the mouse, and the one that the numbers show when there is no mouse: 5 times a second is enough.
  const [pointed, setPointed] = createSignal<number>();
  const [newest, setNewest] = createSignal(0);
  const shown = createMemo(() => pointed() ?? newest());
  const [sort, setSort] = createSignal<Sort>("work");
  // The visitor's own clicks, before the server knows of them.
  const [asked, setAsked] = createSignal<string>();
  const [notice, setNotice] = createSignal("");

  useServerEvent<BeamPushes, "sample">("sample", ({ n, values }) => recording().add(n, values));
  useServerEvent<BeamPushes, "top">("top", ({ n, rows }) => recording().addTop(n, rows));

  // At the start, and after a lost connection.
  createEffect(
    () => ({ to: recording(), history: deep(props.history) }),
    ({ to, history }) => to.addBefore(history.last, history.samples),
  );

  const valueOf = (column: number): number => recording().value(shown(), column);
  const loadNow = (): string => {
    const all = Array.from({ length: props.facts.schedulers }, (_, row) => valueOf(LOAD + row));
    const mean = all.reduce((sum, load) => sum + load, 0) / all.length;
    return Number.isNaN(mean) ? "–" : `${mean.toFixed(1)}% busy`;
  };
  const ago = createMemo(() => {
    newest();
    return Math.max(0, Math.round((recording().last - shown()) / SECOND));
  });
  // The lists come with the visit. The one of the page itself is of its beginning.
  const topThen = createMemo(
    () => recording().topAt(shown()) ?? (ago() < 3 ? props.top : undefined),
  );
  const rows = createMemo((): ReadonlyArray<TopRow> => {
    const by = sort();
    return [...(topThen() ?? [])]
      .sort((a, b) => b[by] - a[by] || (a.id < b.id ? -1 : 1))
      .slice(0, 10);
  });
  createGlide(
    () => table,
    createMemo(() =>
      rows()
        .map((row) => row.id)
        .join(),
    ),
  );

  // Every canvas of the page, with what paints it. One loop paints them all from the same range.
  const canvases = new Map<HTMLCanvasElement, Painter>();
  const Trace = (own: {
    readonly name: string;
    readonly value: string;
    readonly class?: string;
    readonly painter: () => Painter;
  }) => (
    <section class={["trace", own.class]} aria-label={own.name}>
      <h2>
        {own.name} <b>{own.value}</b>
      </h2>
      <canvas
        ref={(canvas) => {
          // Not on the server, where there is no canvas to paint.
          canvases.set(canvas, own.painter());
        }}
        aria-hidden="true"
      />
    </section>
  );

  // From two seconds to all that is recorded.
  const wideOf = (wanted: number): number => {
    const { first, last } = recording();
    return Math.max(2 * SECOND, Math.min(wanted, Math.max(30 * SECOND, last - first)));
  };
  const move = (next: Range): void => {
    const { first, last } = recording();
    const wide = wideOf(next.span);
    const end = Math.min(last, Math.max(Math.min(last, first + wide), next.end));
    range = { span: wide, end };
    setSpan(wide);
    setFollowing(end >= last - 1);
  };

  const onWheel = (event: WheelEvent): void => {
    event.preventDefault();
    const box = traces?.getBoundingClientRect();
    if (!box) {
      return;
    }
    if (Math.abs(event.deltaX) > Math.abs(event.deltaY)) {
      move({ ...range, end: range.end + (event.deltaX / box.width) * range.span });
      return;
    }
    // What is under the mouse stays there. While following, the newest sample stays at the edge instead.
    const part = (event.clientX - box.x) / box.width;
    const wide = wideOf(range.span * Math.exp(event.deltaY * 0.002));
    const fixed = range.end - range.span * (1 - part);
    if (following()) {
      range = { ...range, span: wide };
      setSpan(wide);
    } else {
      move({ span: wide, end: fixed + wide * (1 - part) });
    }
  };

  const partOf = (event: PointerEvent): number => {
    const box = traces?.getBoundingClientRect();
    return box ? Math.min(1, Math.max(0, (event.clientX - box.x) / box.width)) : 0;
  };
  // Kept as a part of the width, so that the number under a resting mouse changes while time moves on.
  let mouse: number | undefined;
  let dragging: { readonly x: number; readonly end: number } | undefined;

  const zoom = (by: number): void => {
    if (following()) {
      range = { ...range, span: wideOf(range.span * by) };
      setSpan(range.span);
    } else {
      move({ ...range, span: range.span * by });
    }
  };

  const onKeyDown = (event: KeyboardEvent): void => {
    const step = range.span / 10;
    if (event.key === "ArrowLeft") {
      move({ ...range, end: range.end - step });
    } else if (event.key === "ArrowRight") {
      move({ ...range, end: range.end + step });
    } else if (event.key === "+" || event.key === "=") {
      zoom(1 / 1.5);
    } else if (event.key === "-") {
      zoom(1.5);
    } else if (event.key === "End") {
      setFollowing(true);
    } else {
      return;
    }
    event.preventDefault();
  };

  const start = async (kind: string): Promise<void> => {
    setAsked(kind);
    setNotice("");
    setFollowing(true);
    try {
      const { ok } = await props.on_start({ kind });
      setNotice(ok ? "" : "Something runs already. Wait a few seconds.");
    } catch {
      setNotice("No answer from the server.");
    }
    setAsked(undefined);
  };

  onSettled(() => {
    if (!root || !traces) {
      return undefined;
    }
    const element = root;
    let colors = readColors(element);
    const scheme = matchMedia("(prefers-color-scheme: dark)");
    const onScheme = (): void => {
      colors = readColors(element);
    };
    scheme.addEventListener("change", onScheme);
    traces.addEventListener("wheel", onWheel, { passive: false });

    let frame = 0;
    let before = performance.now();
    let told = 0;
    const paint = (time: number): void => {
      frame = requestAnimationFrame(paint);
      const steps = (time - before) / 50;
      before = time;
      const { last, empty } = recording();
      if (empty) {
        return;
      }
      if (following()) {
        // Samples come in small bunches. The edge moves evenly, a little behind, and catches up when it is far off.
        const off = last - 2 - range.end;
        range = { ...range, end: Math.abs(off) > 40 ? last - 2 : range.end + steps + off * 0.04 };
      }
      const under = mouse === undefined || dragging ? undefined : at(range, mouse);
      if (time - told > 150 || under !== pointed()) {
        told = time;
        setPointed(under);
        setNewest(Math.min(last, Math.floor(range.end)));
      }

      const scale = devicePixelRatio;
      for (const [canvas, painter] of canvases) {
        const { clientWidth: width, clientHeight: height } = canvas;
        const [wide, tall] = [Math.round(width * scale), Math.round(height * scale)];
        if (canvas.width !== wide || canvas.height !== tall) {
          canvas.width = wide;
          canvas.height = tall;
        }
        const context = canvas.getContext("2d");
        if (context && width > 0) {
          context.setTransform(scale, 0, 0, scale, 0, 0);
          context.clearRect(0, 0, width, height);
          painter(context, { width, height }, range, colors);
          if (under !== undefined) {
            context.fillStyle = colors.cursor;
            context.fillRect((mouse ?? 0) * width, 0, 1, height);
          }
        }
      }
    };
    frame = requestAnimationFrame(paint);
    return () => {
      cancelAnimationFrame(frame);
      scheme.removeEventListener("change", onScheme);
      traces?.removeEventListener("wheel", onWheel);
    };
  });

  return (
    <div
      ref={(element) => {
        root = element;
      }}
      class="beam-island"
      data-lab-shown={props.started + (asked() ? 1 : 0)}
      data-lab-saved={props.started}
    >
      <div class="traces">
        <header class="beam-bar">
          <h1>Inside the BEAM</h1>
          <div class="beam-loads">
            <For each={LOADS}>
              {([kind, label]) => (
                <button
                  type="button"
                  class={["btn btn-sm", { "btn-active": (asked() ?? props.running) === kind }]}
                  disabled={Boolean(asked() ?? props.running)}
                  onClick={() => void start(kind)}
                >
                  {label}
                </button>
              )}
            </For>
          </div>
          <p class="beam-when">
            <Show
              when={following()}
              fallback={
                <button
                  type="button"
                  class="btn btn-sm btn-primary"
                  onClick={() => setFollowing(true)}
                >
                  Back to now
                </button>
              }
            >
              <button type="button" class="btn btn-sm" onClick={() => setFollowing(false)}>
                Pause
              </button>
            </Show>
            <span>{Math.round(span() / SECOND)} s wide</span>
            <span class="join">
              <button
                type="button"
                class="btn btn-sm join-item"
                aria-label="Zoom out"
                onClick={() => zoom(1.5)}
              >
                −
              </button>
              <button
                type="button"
                class="btn btn-sm join-item"
                aria-label="Zoom in"
                onClick={() => zoom(1 / 1.5)}
              >
                +
              </button>
            </span>
          </p>
        </header>

        <div
          ref={(element) => {
            traces = element;
          }}
          class="traces-area"
          role="group"
          tabindex="0"
          aria-label="Measurements over time. Arrow keys move in time, plus and minus zoom, End goes back to now."
          onKeyDown={onKeyDown}
          onPointerDown={(event) => {
            if (event.button !== 0) {
              return;
            }
            dragging = { x: event.clientX, end: range.end };
            event.currentTarget.setPointerCapture(event.pointerId);
          }}
          onPointerMove={(event) => {
            mouse = partOf(event);
            const width = traces?.clientWidth ?? 1;
            if (dragging && Math.abs(event.clientX - dragging.x) > 3) {
              move({
                ...range,
                end: dragging.end - ((event.clientX - dragging.x) / width) * range.span,
              });
            }
          }}
          onPointerUp={() => {
            dragging = undefined;
          }}
          onPointerCancel={() => {
            dragging = undefined;
          }}
          onPointerLeave={() => {
            mouse = undefined;
          }}
          onDblClick={() => setFollowing(true)}
        >
          <Trace
            class="trace-heat"
            name={`${props.facts.schedulers} schedulers`}
            value={loadNow()}
            painter={() => paintHeat(recording())}
          />
          <Trace
            name="Waiting to run"
            value={count(valueOf(QUEUE))}
            painter={() => paintLine(recording(), QUEUE, 4)}
          />
          <Trace
            name="Processes"
            value={count(valueOf(PROCESSES))}
            painter={() => paintLine(recording(), PROCESSES, 100)}
          />
          <Trace
            class="trace-memory"
            name="Memory"
            value={megabytes([0, 1, 2, 3].reduce((sum, kind) => sum + valueOf(MEMORY + kind), 0))}
            painter={() => paintMemory(recording())}
          />
          <canvas
            class="trace-clock"
            ref={(canvas) => {
              canvases.set(canvas, paintClock);
            }}
            aria-hidden="true"
          />
        </div>
        <ul class="memory-key">
          <For each={MEMORY_KINDS}>
            {(kind, index) => (
              <li>
                <i class={`memory-${index()}`} /> {kind}{" "}
                <b>{megabytes(valueOf(MEMORY + index()))}</b>
              </li>
            )}
          </For>
        </ul>
      </div>

      <aside class="beam-side">
        <p class="top-when">
          <Show when={topThen()} fallback="The list of processes starts with your visit">
            {ago() < 3 ? "The busiest processes now" : `The busiest processes ${ago()} s ago`}
          </Show>
        </p>
        <div
          ref={(element) => {
            table = element;
          }}
        >
          <table class="top">
            <thead>
              <tr>
                <th>Process</th>
                <For each={SORTS}>
                  {([by, label]) => (
                    <th>
                      <button
                        type="button"
                        aria-pressed={sort() === by ? "true" : "false"}
                        onClick={() => setSort(by)}
                      >
                        {label}
                      </button>
                    </th>
                  )}
                </For>
              </tr>
            </thead>
            <tbody>
              <For each={rows()} keyed={(row) => row.id}>
                {(row) => (
                  <tr data-card={row().id} data-open={props.selected === row().id ? "" : undefined}>
                    <td>
                      <button
                        type="button"
                        title={row().name}
                        onClick={() =>
                          void props.on_select({
                            id: props.selected === row().id ? null : row().id,
                          })
                        }
                      >
                        {row().name}
                      </button>
                    </td>
                    <td>{count(row().work)}</td>
                    <td>{count(row().memory / 1024)} kB</td>
                    <td>{count(row().queue)}</td>
                  </tr>
                )}
              </For>
            </tbody>
          </table>
        </div>
        {props.process}
        <p class="beam-facts">
          Erlang/OTP {props.facts.otp}, Elixir {props.facts.elixir}. Point at a moment, and the list
          shows the processes of that moment.
        </p>
      </aside>
      <p class="notice" role="status" data-shown={notice() ? "" : undefined}>
        {notice()}
      </p>
    </div>
  );
}
