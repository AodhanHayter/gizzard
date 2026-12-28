// region: component
import { Link, useLive } from "gizzard";
import { For, Show } from "solid-js";

import type { NavBarProps } from "./gizzard.gen";

const BASICS = ["shop", "feed", "panel", "signup", "rsvp"] as const;

export default function NavBar(props: NavBarProps) {
  const live = useLive();
  const current = (page: string) => (props.current === page ? "page" : undefined);
  return (
    <nav class="site-nav">
      <Link navigate="/" class="brand">
        Gizzard
      </Link>
      <Link navigate="/seats" aria-current={current("seats")}>
        Seat map
      </Link>
      <Link navigate="/board" aria-current={current("board")}>
        Team board
      </Link>
      <Link navigate="/beam" aria-current={current("beam")}>
        BEAM monitor
      </Link>
      {/* The small pages, away from the large ones. */}
      <Show when={!["seats", "board", "beam"].includes(props.current)}>
        <For each={BASICS}>
          {(page) => (
            <Link navigate={`/${page}`} class="basic" aria-current={current(page)}>
              {page}
            </Link>
          )}
        </For>
      </Show>
      {/* Only a LiveView that has joined says so, and the server's HTML never does. */}
      <Show when={live.connected()}>
        <span class="badge badge-sm">live</span>
      </Show>
    </nav>
  );
}
// endregion
