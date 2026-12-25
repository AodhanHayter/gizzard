// Records when its prop changes, inside the flush that renders it.
import { isServer } from "@solidjs/web";
import { createRenderEffect } from "solid-js";

import { mark } from "../js/trace";
import type { OrderProps } from "./gizzard.gen";

export default function Order(props: OrderProps) {
  createRenderEffect(
    () => props.count,
    (count) => {
      if (!isServer) {
        mark(`props ${count}`);
      }
    },
  );

  return <p class="count">{props.count}</p>;
}
