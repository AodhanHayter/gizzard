import type { CheckoutProps } from "./gizzard.gen";

export default function Checkout(props: CheckoutProps) {
  return <p>{props.form.id}</p>;
}
