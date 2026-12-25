// Prints every prop it gets, so that a value that reached the browser is in the document.
import type { PersonCardProps } from "./gizzard.gen";

export default function PersonCard(props: PersonCardProps) {
  return (
    <section>
      <h4>{props.person.name}</h4>
      <p class="city">{props.person.address?.city}</p>
      <p class="page">{props.page.results.length}</p>
      <output data-testid="json">{JSON.stringify(props)}</output>
    </section>
  );
}
