import type { BoomRenderProps } from "./gizzard.gen";

export default function BoomRender(props: BoomRenderProps) {
  const text = (): string => {
    if (props.count >= props.fail_at) {
      throw new Error("boom while rendering");
    }
    return `rendered ${props.count}`;
  };

  return <p>{text()}</p>;
}
