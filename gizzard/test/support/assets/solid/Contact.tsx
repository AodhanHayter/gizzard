import { createForm, createUpload } from "gizzard";
import { For } from "solid-js";

import type { ContactProps } from "./gizzard.gen";

// Classes and no DOM ids of its own, because a page holds several.
export default function Contact(props: ContactProps) {
  const form = createForm(() => props.form);
  const photos = createUpload(() => props.photos);
  const email = form.field("email");
  const lines = form.list("lines");

  return (
    <section>
      <input class="email" autocomplete="off" {...email.input()} />
      {/* Its height is kept when it is empty: see `Errors` in Checkout.tsx. */}
      <p class="errors" id={email.errorId} style={{ "min-height": "1.2em" }}>
        {email.errors().join(", ")}
      </p>
      <input
        class="password"
        type="password"
        autocomplete="off"
        {...form.field("password").input()}
      />
      <For each={lines.rows()}>
        {(line) => <input class="name" autocomplete="off" {...line.field("name").input()} />}
      </For>
      <button type="button" class="add-line" onClick={() => lines.add()}>
        Add line
      </button>
      <div class="drop" {...photos.dropTarget()}>
        <button type="button" class="pick" onClick={() => photos.pick()}>
          Choose photos
        </button>
        <button
          type="button"
          class="add"
          onClick={() => photos.add([new File(["added"], "added.png", { type: "image/png" })])}
        >
          Add a photo
        </button>
        <For each={photos.entries()}>{(entry) => <p class="entry">{entry.client_name}</p>}</For>
      </div>
      <button class="submit" {...form.submit()}>
        Save
      </button>
      <p class="state">
        dirty:{String(form.dirty())} pending:{String(form.pending())}
      </p>
    </section>
  );
}
