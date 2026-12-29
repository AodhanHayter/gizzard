// Its part is a chunk of its own, which `lazy` loads.
import { lazy } from "solid-js";

import type { LazyNoteProps } from "./gizzard.gen";

const Part = lazy(() => import("./NotePart"));

export default function LazyNote(props: LazyNoteProps) {
  return (
    <section>
      <Part text={props.note}>{props.children}</Part>
    </section>
  );
}
