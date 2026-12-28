import { createEffect, untrack } from "solid-js";

interface Spot {
  readonly own?: DOMRect;
  /** Of the hand that holds it: the visitor's, or a colleague's. */
  readonly hand?: DOMRect;
}
type Places = ReadonlyMap<string, Spot>;

/** Where each card is on the screen now: in the middle of its way, if it moves, or in somebody's hand. */
function measure(root: HTMLElement): Places {
  const places = new Map<string, Spot>();
  for (const card of root.querySelectorAll<HTMLElement>("[data-card]")) {
    places.set(card.dataset["card"] ?? "", { own: card.getBoundingClientRect() });
  }
  for (const hand of root.querySelectorAll<HTMLElement>("[data-hand]")) {
    for (const id of (hand.dataset["hand"] ?? "").split(" ")) {
      places.set(id, { ...places.get(id), hand: hand.getBoundingClientRect() });
    }
  }
  return places;
}

/**
 * Lets the cards glide to their new places whenever `layout` changes, whoever changed it. An effect of Solid measures
 * in its first half, when the DOM is still the old one, and starts the way in its second half, when it is the new one.
 */
export function createGlide(root: () => HTMLElement | undefined, layout: () => string): void {
  createEffect(
    () => {
      layout();
      const element = untrack(root);
      return element ? measure(element) : undefined;
    },
    (before) => {
      const element = untrack(root);
      if (!element || !before || matchMedia("(prefers-reduced-motion: reduce)").matches) {
        return;
      }
      for (const card of element.querySelectorAll<HTMLElement>("[data-card]")) {
        const { own, hand } = before.get(card.dataset["card"] ?? "") ?? {};
        for (const running of card.getAnimations()) {
          running.cancel();
        }
        const to = card.getBoundingClientRect();
        // A colleague can hold a card that stays where it is while others move.
        const from = own && own.x === to.x && own.y === to.y ? own : (hand ?? own);
        if (!from) {
          card.animate([{ opacity: 0, scale: 0.92 }, {}], { duration: 180, easing: "ease-out" });
        } else if (Math.hypot(from.x - to.x, from.y - to.y) > 1) {
          card.animate(
            [{ translate: `${from.x - to.x}px ${from.y - to.y}px`, zIndex: 2 }, { zIndex: 2 }],
            {
              duration: 240,
              easing: "cubic-bezier(0.2, 0.9, 0.3, 1)",
            },
          );
        }
      }
    },
  );
}
