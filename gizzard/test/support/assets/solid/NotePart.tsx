import type { JSX } from "@solidjs/web";
import { createSignal } from "solid-js";

export default function NotePart(props: { text: string; children?: JSX.Element }) {
  const [clicks, setClicks] = createSignal(0);
  return (
    <div class="part">
      <button type="button" onClick={() => setClicks((n) => n + 1)}>
        {props.text} {clicks()}
      </button>
      {props.children}
    </div>
  );
}
