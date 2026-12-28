import { createSignal } from "solid-js";

export interface View {
  readonly x: number;
  readonly y: number;
  readonly scale: number;
}

interface Point {
  readonly x: number;
  readonly y: number;
}

const MAX_SCALE = 8;
const ALL: View = { x: 0, y: 0, scale: 1 };

/** Pans and zooms an SVG of this size with the mouse, the wheel, touch and buttons. All of it stays in the browser. */
export function createCamera(width: number, height: number) {
  const [view, setView] = createSignal<View>(ALL);
  const [moving, setMoving] = createSignal(false);
  // The newest view. The signal has it only after Solid's next flush.
  let now = ALL;
  let frame = 0;
  let svg: SVGSVGElement | undefined;
  // A drag that ends over a seat is no click on it.
  let dragged = false;
  const fingers = new Map<number, Point>();

  const show = (next: View): void => {
    const scale = Math.min(MAX_SCALE, Math.max(1, next.scale));
    const inside = (offset: number, size: number): number =>
      Math.min(0, Math.max(size - size * scale, offset));
    now = { scale, x: inside(next.x, width), y: inside(next.y, height) };
    setView(now);
  };

  const zoomed = (from: View, scale: number, at: Point): View => {
    const to = Math.min(MAX_SCALE, Math.max(1, scale));
    const by = to / from.scale;
    return { scale: to, x: at.x - (at.x - from.x) * by, y: at.y - (at.y - from.y) * by };
  };

  const flyTo = (to: View): void => {
    cancelAnimationFrame(frame);
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
      show(to);
      return;
    }
    const from = now;
    const start = performance.now();
    const step = (time: number): void => {
      const part = Math.min(1, (time - start) / 420);
      const eased = 1 - (1 - part) ** 3;
      const between = (a: number, b: number): number => a + (b - a) * eased;
      show({
        x: between(from.x, to.x),
        y: between(from.y, to.y),
        scale: between(from.scale, to.scale),
      });
      if (part < 1) {
        frame = requestAnimationFrame(step);
      }
    };
    frame = requestAnimationFrame(step);
  };

  /** From the pixels of the page to the units of the SVG. */
  const locate = (event: Point): Point => {
    const matrix = svg?.getScreenCTM()?.inverse();
    return new DOMPoint(event.x, event.y).matrixTransform(matrix ?? new DOMMatrix());
  };

  const down = (event: PointerEvent): void => {
    if (event.button !== 0) {
      return;
    }
    cancelAnimationFrame(frame);
    if (fingers.size === 0) {
      dragged = false;
    }
    fingers.set(event.pointerId, event);
  };

  const up = (event: PointerEvent): void => {
    fingers.delete(event.pointerId);
    if (fingers.size === 0) {
      setMoving(false);
    }
  };

  const move = (event: PointerEvent): void => {
    const before = fingers.get(event.pointerId);
    if (!before) {
      return;
    }
    // The button went up outside the window, before the map had captured the pointer.
    if (event.buttons === 0) {
      up(event);
      return;
    }
    // Below this it is a click with an unsteady hand.
    if (!dragged && Math.hypot(event.x - before.x, event.y - before.y) < 5) {
      return;
    }
    if (!dragged) {
      dragged = true;
      setMoving(true);
      svg?.setPointerCapture(event.pointerId);
    }
    const [from, to] = [locate(before), locate(event)];
    const other = [...fingers].find(([id]) => id !== event.pointerId)?.[1];
    if (other) {
      const fixed = locate(other);
      const spread = (point: Point): number => Math.hypot(point.x - fixed.x, point.y - fixed.y);
      show(zoomed(now, now.scale * (spread(to) / Math.max(1, spread(from))), fixed));
    } else {
      show({ ...now, x: now.x + to.x - from.x, y: now.y + to.y - from.y });
    }
    fingers.set(event.pointerId, { x: event.x, y: event.y });
  };

  const wheel = (event: WheelEvent): void => {
    event.preventDefault();
    cancelAnimationFrame(frame);
    const lines = event.deltaMode === WheelEvent.DOM_DELTA_LINE ? 16 : 1;
    // A trackpad's pinch arrives as a wheel with `ctrlKey` and small steps.
    const speed = event.ctrlKey ? 0.01 : 0.0022;
    show(zoomed(now, now.scale * Math.exp(-event.deltaY * lines * speed), locate(event)));
  };

  return {
    view,
    moving,
    wasDragged: () => dragged,
    zoomBy: (by: number): void =>
      flyTo(zoomed(now, now.scale * by, { x: width / 2, y: height / 2 })),
    showAll: (): void => flyTo(ALL),
    /** Brings a point of the plan to the middle. */
    flyToPoint: (point: Point, scale: number): void =>
      flyTo({ scale, x: width / 2 - point.x * scale, y: height / 2 - point.y * scale }),
    ref: (element: SVGSVGElement): void => {
      svg = element;
      element.addEventListener("pointerdown", down);
      element.addEventListener("pointermove", move);
      element.addEventListener("pointerup", up);
      element.addEventListener("pointercancel", up);
      // Solid's own wheel listener would be passive, and the page would scroll as well.
      element.addEventListener("wheel", wheel, { passive: false });
    },
  };
}
