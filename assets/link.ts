// LiveView's own link attributes on an `<a>`, which its click handling on `window` picks up. Written without JSX,
// so that the package compiles with `tsc` alone.
import { createComponent, dynamic } from "@solidjs/web";
import type { JSX } from "@solidjs/web";
import { createEffect, merge, omit } from "solid-js";

import { useLive } from "./context.js";
import { refusedLink } from "./diagnostics.js";
import { describeHost } from "./report.js";

const Anchor = dynamic(() => "a", { static: true });

// One of the three, so that a link cannot say two things.
type Destination =
  | { href: string; navigate?: never; patch?: never; replace?: never }
  | { navigate: string; href?: never; patch?: never; replace?: boolean }
  | { patch: string; href?: never; navigate?: never; replace?: boolean };

export type LinkProps = Omit<JSX.AnchorHTMLAttributes<HTMLAnchorElement>, "href"> & Destination;

type Kind = "href" | "navigate" | "patch";

const LIVE_LINK = { href: undefined, navigate: "redirect", patch: "patch" } as const;

// The schemes that `<.link href>` takes, in lower case only, from phoenix_live_view/utils.ex.
const HREF_SCHEME =
  /^(?:https?|ftps?|mailto|news|irc|gopher|nntp|feed|telnet|mms|rtsp|svn|tel|fax|xmpp):$/u;
// Live navigation stays in the application.
const LIVE_SCHEME = /^https?:$/iu;

// What `<.link>` takes for a scheme: all that is before a ":", if no "/", "?" or "#" comes first. So the blanks and
// control characters that a browser would drop make an unknown scheme, and the link is refused.
function refusedScheme(kind: Kind, to: string | undefined): string | undefined {
  const scheme = to === undefined ? undefined : /^[^:/?#]*:/u.exec(to)?.[0];
  if (scheme === undefined || (kind === "href" ? HREF_SCHEME : LIVE_SCHEME).test(scheme)) {
    return undefined;
  }
  return scheme;
}

/**
 * A link as `<.link>` renders it. `navigate` goes to another LiveView and `patch` stays in this one, both without
 * a page load; `href` is an ordinary link. `replace` replaces the browser's history entry.
 *
 * It refuses the destinations that `<.link>` refuses, such as `javascript:`. `<.link>` raises; this renders an `<a>`
 * that leads nowhere and logs `GZ415`, so that one bad value does not take the island down.
 */
export function Link(props: LinkProps): JSX.Element {
  const live = useLive();
  const kind = (): Kind => {
    if (props.navigate !== undefined) {
      return "navigate";
    }
    return props.patch === undefined ? "href" : "patch";
  };
  const to = () => props.navigate ?? props.patch ?? props.href;
  const refused = () => refusedScheme(kind(), to());
  const liveLink = () => (refused() === undefined ? LIVE_LINK[kind()] : undefined);

  createEffect(
    () => ({ kind: kind(), scheme: refused() }),
    (link) => {
      if (link.scheme !== undefined) {
        console.error(refusedLink(describeHost(live.el), link.kind, link.scheme));
      }
    },
  );

  return createComponent(
    Anchor,
    merge(omit(props, "href", "navigate", "patch", "replace"), {
      get href() {
        return refused() === undefined ? to() : undefined;
      },
      get "data-phx-link"() {
        return liveLink();
      },
      get "data-phx-link-state"() {
        if (liveLink() === undefined) {
          return undefined;
        }
        return props.replace === true ? "replace" : "push";
      },
    }),
  );
}
