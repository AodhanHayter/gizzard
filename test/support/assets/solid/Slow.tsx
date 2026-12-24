// Reads data that arrives late, as an island that fetches on its own would.
import { createMemo, Loading } from "solid-js";

export interface SlowProps {
  readonly label: string;
}

export default function Slow(props: SlowProps) {
  const data = createMemo(
    () =>
      new Promise<string>((resolve) => {
        setTimeout(resolve, 100, "data");
      }),
  );

  return (
    <section>
      <h4>{props.label}</h4>
      <Loading fallback={<i>waiting</i>}>
        <p class="data">{data()}</p>
      </Loading>
    </section>
  );
}
