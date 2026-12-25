// `Link` and `useLive().navigate` and `patch`, each way.
import { Link, useLive } from "gizzard";

import type { NavBarProps } from "./gizzard.gen";

export default function NavBar(props: NavBarProps) {
  const live = useLive();

  return (
    <nav>
      <p class="tab">{props.tab}</p>
      <Link class="navigate" navigate="/nav/other">
        other page
      </Link>
      <Link class="patch" patch="/nav?tab=two">
        tab two
      </Link>
      <Link class="replace" patch="/nav?tab=replaced" replace>
        replace
      </Link>
      <Link class="plain" href="/basic">
        plain
      </Link>
      <button type="button" class="navigate-call" onClick={() => live.navigate("/nav/other")}>
        navigate
      </button>
      <button type="button" class="patch-call" onClick={() => live.patch("/nav?tab=three")}>
        patch
      </button>
    </nav>
  );
}
