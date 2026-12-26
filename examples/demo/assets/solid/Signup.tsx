// region: component
import { createForm, createUpload } from "gizzard";
import { For } from "solid-js";

import type { SignupProps } from "./gizzard.gen";

export default function Signup(props: SignupProps) {
  const form = createForm(() => props.form);
  const photos = createUpload(() => props.photos);
  // region: fields
  const email = form.field("email");
  const password = form.field("password");
  const guests = form.list("guests");
  // endregion

  return (
    <section class="flex flex-col gap-2">
      {/* region: field */}
      <label for={email.id}>Email</label>
      <input type="email" class="input" {...email.input()} />
      <p id={email.errorId} class="text-error">
        {email.errors().join(", ")}
      </p>
      {/* endregion */}
      <label for={password.id}>Password</label>
      <input type="password" class="input" {...password.input()} />

      {/* region: list */}
      <For each={guests.rows()}>
        {(guest) => (
          <div class="flex gap-2">
            <input aria-label="Guest" class="input" {...guest.field("name").input()} />
            <button type="button" class="btn" onClick={() => guest.remove()}>
              Remove
            </button>
          </div>
        )}
      </For>
      <button type="button" class="btn" onClick={() => guests.add()}>
        Add a guest
      </button>
      {/* endregion */}

      {/* region: upload */}
      <div {...photos.dropTarget()} class="border p-2">
        <button type="button" class="btn" onClick={() => photos.pick()}>
          Choose photos
        </button>
        <For each={photos.entries()}>
          {(entry) => (
            <p>
              {entry.client_name} {entry.progress}% {entry.errors.join(", ")}
              <button
                type="button"
                class="btn"
                onClick={() => void props.on_cancel({ ref: entry.ref })}
              >
                Cancel
              </button>
            </p>
          )}
        </For>
      </div>
      {/* endregion */}

      <button class="btn btn-primary" {...form.submit()}>
        Sign up
      </button>
    </section>
  );
}
// endregion
