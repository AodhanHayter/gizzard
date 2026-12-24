import { createEffect } from "solid-js";

import type { BoomEffectProps } from "./gizzard.gen";

export default function BoomEffect(props: BoomEffectProps) {
  createEffect(
    () => props.count,
    (count) => {
      if (count > 0) {
        throw new Error("boom in an effect");
      }
    },
  );

  return <p>effect {props.count}</p>;
}
