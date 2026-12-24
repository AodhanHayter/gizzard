import { createEffect } from "solid-js";

export interface BoomEffectProps {
  readonly count: number;
}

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
