import type { BeamPushes } from "../gizzard.gen";

export type TopRow = BeamPushes["top"]["rows"][number];

/** The columns of a sample, as `Demo.Beam` writes them. The load of each scheduler follows from `LOAD` on. */
export const QUEUE = 0;
export const PROCESSES = 1;
export const MEMORY = 2;
export const LOAD = 6;

// Almost seven minutes at 20 samples a second.
const SIZE = 8192;

/** What the browser has seen, by the number of the sample. Not reactive: the painter reads it for each frame. */
export class Recording {
  readonly columns: number;
  #first = 0;
  #count = 0;
  #data: Float32Array;
  #tops: Array<{ readonly n: number; readonly rows: ReadonlyArray<TopRow> }> = [];

  constructor(schedulers: number) {
    this.columns = LOAD + schedulers;
    this.#data = new Float32Array(SIZE * this.columns);
  }

  get first(): number {
    return this.#first;
  }

  /** The number of the newest sample. */
  get last(): number {
    return this.#first + this.#count - 1;
  }

  get empty(): boolean {
    return this.#count === 0;
  }

  add(n: number, values: ArrayLike<number>): void {
    if (this.empty || n - this.last > SIZE / 2) {
      this.#first = n;
      this.#count = 0;
    } else if (n <= this.last) {
      return;
    }
    // A sample that never came leaves a gap.
    const missing = n - this.#first - this.#count;
    this.#makeRoom(missing + 1);
    this.#data.fill(Number.NaN, this.#count * this.columns, (this.#count + missing) * this.columns);
    this.#count += missing;
    // Never more than a sample holds, whatever the server sends.
    for (let column = 0; column < this.columns; column += 1) {
      this.#data[this.#count * this.columns + column] = values[column] ?? Number.NaN;
    }
    this.#count += 1;
  }

  /** What the server measured before. The first pushes can be here already, and they stay. */
  addBefore(last: number, samples: ReadonlyArray<ReadonlyArray<number> | null>): void {
    const [first, count, data] = [this.#first, this.#count, this.#data];
    const start = last - samples.length + 1;
    if (samples.length === 0 || (count > 0 && start >= first)) {
      // Nothing new, or what a connection that was lost for a while has missed.
      samples.forEach((values, index) => values && this.add(start + index, values));
      return;
    }
    this.#data = new Float32Array(SIZE * this.columns);
    this.#count = 0;
    samples.forEach((values, index) => values && this.add(start + index, values));
    for (let index = 0; index < count; index += 1) {
      const values = data.subarray(index * this.columns, (index + 1) * this.columns);
      if (!Number.isNaN(values[0])) {
        this.add(first + index, values);
      }
    }
  }

  addTop(n: number, rows: ReadonlyArray<TopRow>): void {
    this.#tops = [...this.#tops.slice(-400), { n, rows }];
  }

  value(n: number, column: number): number {
    const index = n - this.#first;
    return index >= 0 && index < this.#count
      ? (this.#data[index * this.columns + column] ?? Number.NaN)
      : Number.NaN;
  }

  /** The busiest processes as they were then. */
  topAt(n: number): ReadonlyArray<TopRow> | undefined {
    return this.#tops.filter((top) => top.n <= n).at(-1)?.rows;
  }

  #makeRoom(more: number): void {
    if (this.#count + more <= SIZE) {
      return;
    }
    const drop = Math.max(this.#count + more - SIZE, SIZE / 8);
    this.#data.copyWithin(0, drop * this.columns, this.#count * this.columns);
    this.#first += drop;
    this.#count -= drop;
  }
}
