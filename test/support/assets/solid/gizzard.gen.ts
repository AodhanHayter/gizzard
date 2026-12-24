// Written by hand in place of the file that Gizzard will generate from the declarations in islands.ex. The
// schema digests are checked against those declarations by test/gizzard/registry_test.exs.
import { defineIslands } from "gizzard";
import type { Island } from "gizzard";

import type { BoomEffectProps } from "./BoomEffect";
import type { BoomRenderProps } from "./BoomRender";
import type { CounterProps } from "./Counter";
import type { ProbeProps } from "./Probe";
import type { RowsProps } from "./Rows";
import type { SlowProps } from "./Slow";

export const { hooks, ready, render } = defineIslands({
  probe: { schema: "3B8F3CF3", load: () => import("./Probe") } satisfies Island<ProbeProps>,
  rows: { schema: "E7FBB34B", load: () => import("./Rows") } satisfies Island<RowsProps>,
  coded_rows: {
    schema: "3C03E28A",
    keys: { items: "code" },
    load: () => import("./Rows"),
  } satisfies Island<RowsProps>,
  counter: { schema: "21FA1509", load: () => import("./Counter") } satisfies Island<CounterProps>,
  boom_render: {
    schema: "214AEF3F",
    load: () => import("./BoomRender"),
  } satisfies Island<BoomRenderProps>,
  boom_effect: {
    schema: "520C79A0",
    load: () => import("./BoomEffect"),
  } satisfies Island<BoomEffectProps>,
  slow: { schema: "A5DD77FB", load: () => import("./Slow") } satisfies Island<SlowProps>,
});
