import { createMemo, For } from "solid-js";

import type { Seat } from "./seats";

type Vector = readonly [x: number, y: number, z: number];

const WIDTH = 320;
const HEIGHT = 180;
// Of the lens: about 60 degrees from left to right.
const FOCUS = 280;
// Where each stands, how tall, and what they play: a path in units of their height.
const PLAYERS: ReadonlyArray<readonly [x: number, y: number, tall: number, plays: string]> = [
  // A violin and its bow.
  [
    -3.4,
    0.6,
    1.72,
    "M.04 -.74 L.34 -.66 L.33 -.62 L.2 -.62 Q.1 -.58 .05 -.66Z M.22 -.86 L.12 -.46 L.1 -.47Z",
  ],
  // A double bass.
  [
    -1.7,
    -0.5,
    1.85,
    "M.2 -1.06 L.24 -1.06 L.25 -.66 Q.38 -.6 .32 -.42 Q.44 -.3 .38 -.12 Q.24 0 .08 -.12 Q.02 -.3 .13 -.42 Q.08 -.6 .2 -.66Z",
  ],
  // A microphone on its stand.
  [
    0,
    0.9,
    1.68,
    "M.17 0 L.18 -.8 L.2 -.8 L.21 0Z M.1 -.8 h.11 v-.05 h-.11Z M.1 0 h.18 v-.02 h-.18Z",
  ],
  // A saxophone.
  [
    1.5,
    -0.4,
    1.8,
    "M.06 -.76 L.14 -.72 L.17 -.46 Q.19 -.4 .24 -.46 L.31 -.56 L.35 -.52 L.27 -.36 Q.14 -.26 .1 -.44Z",
  ],
];

const minus = (a: Vector, b: Vector): Vector => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const dot = (a: Vector, b: Vector): number => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a: Vector, b: Vector): Vector => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];
const unit = (a: Vector): Vector => {
  const length = Math.sqrt(dot(a, a));
  return [a[0] / length, a[1] / length, a[2] / length];
};

/** In metres: x to the right, y from the stage to the audience, z up. The stage is around 0, 0 and one metre high. */
function lookFrom(seat: Seat) {
  const eye: Vector = [(seat.x - 560) / 20, (seat.y - 76) / 20, seat.height + 1.25];
  const ahead = unit(minus([0, 0, 1.3], eye));
  const right = unit([-ahead[1], ahead[0], 0]);
  const above = cross(ahead, right);

  const project = (point: Vector): { x: number; y: number; scale: number } => {
    const from = minus(point, eye);
    const scale = FOCUS / Math.max(0.3, dot(from, ahead));
    return {
      scale,
      x: WIDTH / 2 + dot(from, right) * scale,
      y: HEIGHT / 2 - dot(from, above) * scale,
    };
  };
  const shape = (...points: ReadonlyArray<Vector>): string =>
    points
      .map(project)
      .map(({ x, y }) => `${x.toFixed(1)},${y.toFixed(1)}`)
      .join(" ");

  // The heads of the three rows in front, a little to the side as in a hall with staggered seats.
  const flat = unit([ahead[0], ahead[1], 0]);
  const heads = [3, 2, 1]
    .filter((row) => row <= seat.rowIndex)
    .flatMap((row) =>
      [-1.4, -0.82, -0.27, 0.27, 0.82, 1.4].map((side) => {
        const at = project([
          eye[0] + flat[0] * row * 0.85 + right[0] * (side + (row % 2) * 0.1),
          eye[1] + flat[1] * row * 0.85 + right[1] * (side + (row % 2) * 0.1),
          eye[2] - row * seat.rake - 0.26,
        ]);
        return { ...at, near: row };
      }),
    );
  return { project, shape, heads };
}

/** What you see from a seat, drawn in the browser while the pointer moves over the map. */
export default function SeatView(props: { readonly seat: Seat }) {
  const scene = createMemo(() => lookFrom(props.seat));
  return (
    <svg
      viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
      class="seat-view"
      role="img"
      aria-label={`The stage from ${props.seat.name}`}
    >
      <rect width={WIDTH} height={HEIGHT} fill="#140a0d" />
      {/* The wall behind the stage, lit from below, and the curtains. */}
      <polygon
        fill="#7a3322"
        points={scene().shape([-6, -2.4, 1], [6, -2.4, 1], [6, -2.4, 7.6], [-6, -2.4, 7.6])}
      />
      <polygon
        fill="#b5563a"
        points={scene().shape([-5, -2.4, 1], [5, -2.4, 1], [2.6, -2.4, 5.4], [-2.6, -2.4, 5.4])}
      />
      <For each={[-1, 1]}>
        {(side) => (
          <polygon
            fill="#4a1420"
            points={scene().shape(
              [side * 5.7, -2.2, 0],
              [side * 9.5, -1.6, 0],
              [side * 9.5, -1.6, 9],
              [side * 5.1, -2.2, 9],
            )}
          />
        )}
      </For>
      {/* The floor of the stage and its front. */}
      <polygon
        fill="#e0a468"
        points={scene().shape([-6, -2.4, 1], [6, -2.4, 1], [4.9, 2.4, 1], [-4.9, 2.4, 1])}
      />
      <polygon
        fill="#3a1b14"
        points={scene().shape([-4.9, 2.4, 1], [4.9, 2.4, 1], [4.9, 2.4, 0], [-4.9, 2.4, 0])}
      />
      {/* The piano. */}
      <polygon
        fill="#170c0c"
        points={scene().shape([2.3, 0.9, 2], [4.4, 0.6, 2], [4.2, -1.2, 2], [2.6, -0.7, 2])}
      />
      <polygon
        fill="#241313"
        points={scene().shape([2.3, 0.9, 2], [4.4, 0.6, 2], [4.4, 0.6, 1.4], [2.3, 0.9, 1.4])}
      />
      <For each={PLAYERS}>
        {([x, y, tall, plays]) => {
          const feet = () => scene().project([x, y, 1]);
          const size = () => feet().scale * tall;
          return (
            <g transform={`translate(${feet().x} ${feet().y}) scale(${size()})`} fill="#1c0e10">
              <ellipse cx="0" cy="0" rx="0.24" ry="0.05" opacity="0.35" />
              <path d="M-.11 0 L-.13 -.5 Q-.15 -.8 0 -.82 Q.15 -.8 .13 -.5 L.11 0Z" />
              <circle cx="0" cy="-0.91" r="0.075" />
              <path d={plays} fill="#3b1a12" />
            </g>
          );
        }}
      </For>
      <polygon
        fill="#ffe2ad"
        opacity="0.13"
        points={scene().shape([-3, -1, 8], [-2.4, -1, 8], [1.4, 1.8, 1], [-3.2, 1.8, 1])}
      />
      <polygon
        fill="#ffe2ad"
        opacity="0.13"
        points={scene().shape([3, -1, 8], [2.4, -1, 8], [-1.4, 1.8, 1], [3.2, 1.8, 1])}
      />
      <For each={scene().heads}>
        {(head) => (
          <g fill={head.near === 1 ? "#0b0607" : "#120a0c"}>
            <circle cx={head.x} cy={head.y} r={head.scale * 0.11} />
            <ellipse
              cx={head.x}
              cy={head.y + head.scale * 0.34}
              rx={head.scale * 0.23}
              ry={head.scale * 0.2}
            />
          </g>
        )}
      </For>
    </svg>
  );
}
