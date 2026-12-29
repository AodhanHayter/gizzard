// One `Link` for each row, of the kind that the row names.
import { Link } from "gizzard";
import { For, Match, Switch } from "solid-js";

import type { LinksProps } from "./gizzard.gen";

function Row(props: { link: LinksProps["links"][number] }) {
  return (
    <Switch
      fallback={
        <Link id={props.link.id} href={props.link.to}>
          {props.link.id}
        </Link>
      }
    >
      <Match when={props.link.kind === "navigate"}>
        <Link id={props.link.id} navigate={props.link.to}>
          {props.link.id}
        </Link>
      </Match>
      <Match when={props.link.kind === "patch"}>
        <Link id={props.link.id} patch={props.link.to}>
          {props.link.id}
        </Link>
      </Match>
    </Switch>
  );
}

export default function Links(props: LinksProps) {
  return (
    <For each={props.links}>
      {(link) => (
        <p>
          <Row link={link} />
        </p>
      )}
    </For>
  );
}
