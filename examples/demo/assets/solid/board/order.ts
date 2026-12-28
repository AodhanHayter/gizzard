import type { BoardProps } from "../gizzard.gen";

export type Card = Omit<BoardProps["cards"][number], "__dom_id">;

export interface Place {
  readonly id: string;
  readonly column: string;
  readonly rank: number;
}

export const inOrder = (cards: ReadonlyArray<Card>): ReadonlyArray<Card> =>
  [...cards].sort((a, b) => a.rank - b.rank || (a.id < b.id ? -1 : 1));

/**
 * The places of `ids` when they go into a column at `index`, each between its new neighbours. `cards` is the column in
 * order, without the moved ones. The server stores these numbers, so its answer changes nothing on the screen.
 */
export function placesFor(
  ids: ReadonlyArray<string>,
  column: string,
  cards: ReadonlyArray<Card>,
  index: number,
): ReadonlyArray<Place> {
  const before = cards[index - 1]?.rank;
  const after = cards[index]?.rank;
  const parts = ids.length + 1;
  const low = before ?? (after ?? 0) - parts;
  const step = ((after ?? low + parts) - low) / parts;
  if (step > 1e-6) {
    return ids.map((id, position) => ({ id, column, rank: low + step * (position + 1) }));
  }
  // After very many moves to one spot there is no number left between two cards. The column is numbered anew.
  const all = cards.map((card) => card.id);
  return [...all.slice(0, index), ...ids, ...all.slice(index)].map((id, rank) => ({
    id,
    column,
    rank,
  }));
}
