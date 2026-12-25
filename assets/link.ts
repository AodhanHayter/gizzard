// LiveView's own link attributes on an `<a>`, which its click handling on `window` picks up. Written without JSX,
// so that the package compiles with `tsc` alone.
import { createComponent, dynamic } from "@solidjs/web";
import type { JSX } from "@solidjs/web";
import { merge, omit } from "solid-js";

const Anchor = dynamic(() => "a", { static: true });

// One of the three, so that a link cannot say two things.
type Destination =
  | { href: string; navigate?: never; patch?: never; replace?: never }
  | { navigate: string; href?: never; patch?: never; replace?: boolean }
  | { patch: string; href?: never; navigate?: never; replace?: boolean };

export type LinkProps = Omit<JSX.AnchorHTMLAttributes<HTMLAnchorElement>, "href"> & Destination;

/**
 * A link as `<.link>` renders it. `navigate` goes to another LiveView and `patch` stays in this one, both without
 * a page load; `href` is an ordinary link. `replace` replaces the browser's history entry.
 */
export function Link(props: LinkProps): JSX.Element {
  const kind = () => {
    if (props.navigate !== undefined) {
      return "redirect";
    }
    return props.patch === undefined ? undefined : "patch";
  };
  return createComponent(
    Anchor,
    merge(omit(props, "href", "navigate", "patch", "replace"), {
      get href() {
        return props.navigate ?? props.patch ?? props.href;
      },
      get "data-phx-link"() {
        return kind();
      },
      get "data-phx-link-state"() {
        if (kind() === undefined) {
          return undefined;
        }
        return props.replace === true ? "replace" : "push";
      },
    }),
  );
}
