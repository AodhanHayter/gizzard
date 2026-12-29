// Records when its event goes out and is replied to, when the server's push arrives and when its prop changes,
// inside the flush that renders it.
import { isServer } from "@solidjs/web";
import { useServerEvent } from "gizzard";
import { createRenderEffect } from "solid-js";

import { mark } from "../js/trace";
import type { OrderProps, OrderPushes } from "./gizzard.gen";

export default function Order(props: OrderProps) {
  useServerEvent<OrderPushes>("bumped", ({ count }) => {
    mark(`island push ${count}`);
  });

  createRenderEffect(
    () => props.count,
    (count) => {
      if (!isServer) {
        mark(`props ${count}`);
      }
    },
  );

  const bump = async () => {
    mark("island event");
    const { count } = await props.on_bump({});
    mark(`island reply ${count}`);
  };

  return (
    <section>
      <p class="count">{props.count}</p>
      <button type="button" onClick={() => void bump()}>
        bump
      </button>
    </section>
  );
}
