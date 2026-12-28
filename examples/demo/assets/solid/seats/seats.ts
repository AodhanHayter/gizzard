import type { SeatMapProps } from "../gizzard.gen";

export const isElement = (target: EventTarget | null): target is Element =>
  target !== null && "closest" in target;

export interface Seat {
  readonly id: string;
  readonly section: string;
  readonly name: string;
  readonly number: number;
  readonly price: number;
  readonly x: number;
  readonly y: number;
  /** Of the row's floor over the hall's, in metres. */
  readonly height: number;
  readonly rake: number;
  readonly rowIndex: number;
}

/** The seats, row by row from the stage to the back. A seat's id is made as `Demo.Tickets.Venue` makes it. */
export const rowsOf = (sections: SeatMapProps["sections"]): ReadonlyArray<ReadonlyArray<Seat>> =>
  sections.flatMap((section) =>
    section.rows.map((row, rowIndex) =>
      Array.from({ length: row.xy.length / 2 }, (_, index) => ({
        id: `${section.id}-${row.label}-${index + 1}`,
        section: section.id,
        name: `${section.name}, row ${row.label}, seat ${index + 1}`,
        number: index + 1,
        price: section.price,
        x: row.xy[index * 2] ?? 0,
        y: row.xy[index * 2 + 1] ?? 0,
        height: section.rise + rowIndex * section.rake,
        rake: section.rake,
        rowIndex,
      })),
    ),
  );

/** The seat that an arrow key leads to: along the row, or to the nearest one of the next row. */
export function neighbour(
  rows: ReadonlyArray<ReadonlyArray<Seat>>,
  from: Seat,
  key: string,
): Seat | undefined {
  const at = rows.findIndex((row) => row.includes(from));
  const row = rows[at] ?? [];
  if (key === "ArrowLeft") {
    return row[row.indexOf(from) - 1];
  }
  if (key === "ArrowRight") {
    return row[row.indexOf(from) + 1];
  }
  const next = rows[key === "ArrowUp" ? at - 1 : at + 1] ?? [];
  return next.reduce<Seat | undefined>(
    (best, seat) => (best && Math.abs(best.x - from.x) <= Math.abs(seat.x - from.x) ? best : seat),
    undefined,
  );
}
