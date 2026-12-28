import { LOAD, MEMORY } from "./recording";
import type { Recording } from "./recording";

/** The part of time that is on the screen: `span` samples up to `end`. Both have fractions while it moves. */
export interface Range {
  readonly end: number;
  readonly span: number;
}

export interface Colors {
  readonly line: string;
  readonly fill: string;
  readonly quiet: string;
  readonly cursor: string;
  readonly heat: ReadonlyArray<readonly [number, number, number]>;
  readonly memory: ReadonlyArray<string>;
}

type Painter = (
  context: CanvasRenderingContext2D,
  size: { readonly width: number; readonly height: number },
  range: Range,
  colors: Colors,
) => void;

export const at = (range: Range, part: number): number =>
  Math.floor(range.end - range.span + part * range.span);

/** The largest value of a column among the samples of one pixel, so that a short peak is never skipped. */
const peak = (recording: Recording, column: number, from: number, to: number): number => {
  let most = Number.NaN;
  for (let n = from; n <= to; n += 1) {
    const value = recording.value(n, column);
    if (!(most >= value) && !Number.isNaN(value)) {
      most = value;
    }
  }
  return most;
};

/** Calls `draw` with each pixel's x and the first and last sample under it. */
const eachPixel = (
  width: number,
  range: Range,
  draw: (x: number, from: number, to: number) => void,
): void => {
  for (let x = 0; x < width; x += 1) {
    const from = at(range, x / width);
    draw(x, from, Math.max(from, at(range, (x + 1) / width) - 1));
  }
};

/** One line, on a scale that follows the largest value that is on the screen. */
export function paintLine(recording: Recording, column: number, least: number): Painter {
  let top = least;
  return (context, { width, height }, range, colors) => {
    const values: Array<number> = [];
    let most = least;
    eachPixel(width, range, (_x, from, to) => {
      const value = peak(recording, column, from, to);
      values.push(value);
      most = value > most ? value : most;
    });
    // Glides to a new scale instead of jumping.
    top += (most * 1.12 - top) * 0.18;
    const y = (value: number): number => height - 1 - (value / top) * (height - 3);

    context.beginPath();
    let open = false;
    values.forEach((value, x) => {
      if (Number.isNaN(value)) {
        open = false;
      } else if (open) {
        context.lineTo(x, y(value));
      } else {
        context.moveTo(x, y(value));
        open = true;
      }
    });
    context.strokeStyle = colors.line;
    context.lineWidth = 1.5;
    context.lineJoin = "round";
    context.stroke();

    context.beginPath();
    values.forEach((value, x) => {
      if (!Number.isNaN(value)) {
        context.rect(x, y(value), 1, height - y(value));
      }
    });
    context.fillStyle = colors.fill;
    context.fill();
  };
}

/** The four kinds of memory on top of each other. */
export function paintMemory(recording: Recording): Painter {
  let top = 1;
  return (context, { width, height }, range, colors) => {
    const heights: Array<ReadonlyArray<number>> = [];
    let most = 1;
    eachPixel(width, range, (_x, _from, to) => {
      let sum = 0;
      const stack = colors.memory.map((_, kind) => {
        sum += recording.value(to, MEMORY + kind);
        return sum;
      });
      heights.push(stack);
      most = sum > most ? sum : most;
    });
    top += (most * 1.12 - top) * 0.18;
    // From the highest down, so that each covers the lower part of the one before.
    for (let kind = colors.memory.length - 1; kind >= 0; kind -= 1) {
      context.beginPath();
      heights.forEach((stack, x) => {
        const value = stack[kind] ?? Number.NaN;
        if (!Number.isNaN(value)) {
          const tall = (value / top) * (height - 2);
          context.rect(x, height - tall, 1, tall);
        }
      });
      context.fillStyle = colors.memory[kind] ?? "";
      context.fill();
    }
  };
}

/** A row for each scheduler, and the busier it was, the hotter its colour. */
export function paintHeat(recording: Recording): Painter {
  const small = document.createElement("canvas");
  const smallContext = small.getContext("2d");
  return (context, { width, height }, range, colors) => {
    const rows = recording.columns - LOAD;
    if (!smallContext || width < 1) {
      return;
    }
    if (small.width !== width || small.height !== rows) {
      small.width = width;
      small.height = rows;
    }
    const image = smallContext.createImageData(width, rows);
    eachPixel(width, range, (x, from, to) => {
      for (let row = 0; row < rows; row += 1) {
        const load = peak(recording, LOAD + row, from, to);
        if (!Number.isNaN(load)) {
          const [red, green, blue] =
            colors.heat[Math.min(100, Math.max(0, Math.round(load)))] ?? ([0, 0, 0] as const);
          image.data.set([red, green, blue, 255], (row * width + x) * 4);
        }
      }
    });
    smallContext.putImageData(image, 0, 0);
    context.imageSmoothingEnabled = false;
    context.drawImage(small, 0, 0, width, height);
    // The lines between the schedulers.
    for (let row = 1; row < rows; row += 1) {
      context.clearRect(0, Math.round((row * height) / rows), width, 1);
    }
  };
}

const STEPS = [1, 2, 5, 10, 15, 30, 60, 120] as const;

/** The time of day under the lines. A sample's number is the time in steps of 50 ms. */
export const paintClock: Painter = (context, { width }, range, colors) => {
  const seconds = range.span / 20;
  const step = (STEPS.find((each) => (each / seconds) * width >= 90) ?? 300) * 20;
  context.fillStyle = colors.quiet;
  context.font = "11px system-ui, sans-serif";
  context.textAlign = "center";
  const start = range.end - range.span;
  for (let n = Math.ceil(start / step) * step; n <= range.end; n += step) {
    const x = ((n - start) / range.span) * width;
    context.fillRect(x, 0, 1, 4);
    if (x > 30 && x < width - 30) {
      context.fillText(new Date(n * 50).toLocaleTimeString("en-GB"), x, 16);
    }
  }
};

/** From cold to hot, in 101 steps, between colours that CSS gives as `r, g, b`. */
export const heatOf = (stops: ReadonlyArray<readonly [number, number, number]>): Colors["heat"] =>
  Array.from({ length: 101 }, (_, load) => {
    // The low loads differ the most in what they say.
    const place = Math.sqrt(load / 100) * (stops.length - 1);
    const index = Math.min(stops.length - 2, Math.floor(place));
    const part = place - index;
    const [low, high] = [stops[index], stops[index + 1]];
    const mix = (channel: 0 | 1 | 2): number =>
      Math.round((low?.[channel] ?? 0) * (1 - part) + (high?.[channel] ?? 0) * part);
    return [mix(0), mix(1), mix(2)];
  });

export type { Painter };
