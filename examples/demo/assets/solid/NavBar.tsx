// region: component
import { Link, useLive } from "gizzard";
import { For, Show } from "solid-js";

import type { NavBarProps } from "./gizzard.gen";

const PAGES = ["shop", "feed", "panel", "signup", "rsvp"] as const;

export default function NavBar(props: NavBarProps) {
  const live = useLive();
  return (
    <nav class="flex gap-4 p-4">
      <Link navigate="/" class="font-bold">
        Gizzard
      </Link>
      <For each={PAGES}>
        {(page) => (
          <Link navigate={`/${page}`} class={props.current === page ? "link" : "link link-hover"}>
            {page}
          </Link>
        )}
      </For>
      {/* Only a LiveView that has joined says so, and the server's HTML never does. */}
      <Show when={live.connected()}>
        <span class="badge">live</span>
      </Show>
    </nav>
  );
}
// endregion
