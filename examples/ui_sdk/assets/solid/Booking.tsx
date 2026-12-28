// region: booking
import { createForm } from "gizzard";

import type { BookingProps } from "./gizzard.gen";
import { SearchCombobox } from "./ui/Combobox";
import { Labelled } from "./ui/Labelled";
import { OptionSelect } from "./ui/Select";

export default function Booking(props: BookingProps) {
  const form = createForm(() => props.form);
  const email = form.field("email");
  const plan = form.field("plan");
  const city = form.field("city");

  return (
    <section class="grid gap-4">
      <Labelled id={email.id} label="Email" errorId={email.errorId} errors={email.errors()}>
        <input type="email" data-slot="input" {...email.input()} />
      </Labelled>

      <Labelled id={plan.id} label="Plan" errorId={plan.errorId} errors={plan.errors()}>
        <select {...plan.hidden()} />
        <OptionSelect
          value={plan.value()}
          onChange={(value) => plan.set(value)}
          options={props.plans}
          control={plan.control()}
        />
      </Labelled>

      <Labelled id={city.id} label="City" errorId={city.errorId} errors={city.errors()}>
        <select {...city.hidden()} />
        <SearchCombobox
          value={city.value()}
          onChange={(value) => city.set(value)}
          chosen={props.city}
          search={async (query) => (await props.on_search({ query })).cities}
          control={city.control()}
        />
      </Labelled>

      <button data-slot="button" {...form.submit()}>
        Book
      </button>
    </section>
  );
}
// endregion
