# Phase 6 notes

Phase 6 built forms and uploads: `{:form, shape}` props, `createForm`, `:upload` props and `createUpload`, for
Ecto changesets, plain maps and AshPhoenix forms.

`devenv shell -- mix test.all` passed with 381 Elixir tests and, in each of Chromium, Firefox and WebKit, the
browser suite, lint and format. `GIZZARD_LIVE_VIEW=main` passed against LiveView's `main` at `a2024fb5`
(`1.3.0-dev`).

## The spikes

`test/browser/spike-forms.spec.ts` keeps them, on the pages of `test/support/live/spike_live.ex`, with no code of
Gizzard. All of them pass in Chromium, Firefox and WebKit, on LiveView 1.2.18. **External controls work as the
design assumes, so the design is built.** No behaviour differed between the browsers.

| Spike | Result in the three browsers |
|---|---|
| `phx-change` from controls in an ignored element, joined by `form` | Works, with `_target` and `_unused_` markers |
| `phx-debounce` on such a control | Works. Leaving the control sends at once |
| Enter in a text control | Submits, with every field marked as used |
| `phx-submit` lock and unlock | The form gets `phx-submit-loading` until the reply. **LiveView disables no button and locks no input inside an ignored element**, so the runtime disables the submit button itself |
| Checkbox, radio, select, multi-select, textarea, number, date, password | Send their values. An unchecked box, an empty radio group and an empty multi-select send nothing |
| A control that the client adds or removes | Takes part, or stops, at once |
| Recovery after a disconnect and after a crash | Works for every control above |
| Ecto `<name>_sort` and `<name>_drop` | Add, remove and move work. A list whose rows are all removed stays empty only with a permanent `<name>_drop[]` with an empty value. **A new order of a `has_many` is kept only if the child records its position** (`cast_assoc` with a `with:` of arity 3) |
| AshPhoenix `_add_<name>`, `_drop_<name>`, `_sort_<name>` | Work with `forms: [auto?: true]`. `_sort_<name>` holds, at position i, the *new position* of row i, the inverse of Ecto's list. A list whose rows are all removed stays empty through `_touched` |
| `live_file_input` in a form apart | The picker opens from a button elsewhere, the hook's `upload/2` and drag and drop add files, errors, cancel, progress and auto upload work, and a submit consumes the entries |

Two decisions follow from the spikes:

- **LiveView skips ignored elements when it locks a submitted form.** The smallest addition: `submit()` disables
  its button while the form is submitting.
- **Hidden inputs inside the companion form fall behind the controls.** A `phx-change` locks the form, so LiveView
  holds its patches until the reply, while the island beside it already shows the reply to an earlier change. Its
  row 0 is then the old row 1, and the form's hidden `id` of row 0 is still the old row 0's. A change sent then
  would write one row's values to another record. `createForm` therefore renders the structural hidden inputs from
  the prop, beside its controls, and the companion form holds only the file inputs. See "Deviations".

## Deviations from the design

| Section | What the code does | Why |
|---|---|---|
| 3.2 | A field that is submitted and never sent back is `{:write_only, type}` in the shape | The design names the feature and no syntax |
| 3.2 | A form's fields are scalars, scalar structs, `Gizzard.Type`s, lists of those, `{:write_only, _}`, shapes and lists of shapes. `{Module, fields}` and Ash resources are refused (`GZ112`) | A control holds text, a choice or a box. A shape says which fields |
| 3.2 | A form or upload attribute is `required: true`, and an island has one form | One `<form>` stands beside an island, and `createForm` cannot render a form that is absent |
| 3.4 | `createForm` also has `list().errors()`, and `input()` takes `type`, `value` and `debounce` | A checkbox or radio cannot be told from a text input otherwise |
| 3.4 | `createUpload().add` uses `uploadTo` with the island's `phx-target`; cancelling is the application's event | As the brief asks |
| 6.2 | The wire also holds `ref` (the companion form's DOM id), `hidden`, `forms` (nested single forms), and on a list `add`, `sort`, `drop`, `order` and `errors` | The client needs the param names, and they differ between Ecto and AshPhoenix |
| 6.2 | A value is the text a control holds, a boolean or a list of texts | So that invalid text survives, and one rule covers every type |
| 7.5 | **The structural hidden inputs are rendered by `createForm` from the prop, not by the companion form** | The spike above: the companion form is locked while a change is unanswered |
| 7.5 | The companion form is a plain `<form id="gz:<id>:_form">`, not `<.form for={@form}>` | An island with uploads alone has no form, and `<id>-form` can be another island's id (phase 4, finding 8) |
| 7.5 | The runtime writes values into the controls; `value` and `checked` are attributes only while the server renders | A controlled `value` attribute erases a number input's "1e", cannot select a multi-select's options, and would overwrite text typed before hydration |
| 7.5 | Debounce is 300 ms for every control but a checkbox or radio, which send at once | A click that waits 300 ms feels broken; a select waits, because `input()` cannot tell it from a text input |
| 7.5 | Besides the focused control and an unanswered change, a draft is kept until a change that holds it has been sent | Between a keystroke and the debounced send, a control that is not focused (a select set by code, text typed before the join) was overwritten by an older reply |
| 7.5 | After a submit's reply, every draft is replaced, the focused control's too, except what was edited since | "The server's new form replaces the draft". LiveView focuses the control again after the reply |
| 7.5 | A submit button is disabled and the text controls are read-only while a submit is unanswered | LiveView skips ignored elements when it locks a form, and with uploads it reads the form only after them |
| 7.5 | A write-only draft is kept until a submit is answered with a valid form | The server has no value to replace it with |
| 7.5 | `dirty()` compares with the values first shown, or those after the last valid submit; `reset()` drops the drafts | The server owns the values; to empty a form it assigns a new one |
| 7.5 | List operations queue and go one at a time, as hidden inputs that stay until the reply | Each is computed from the rows the last one left, and a submit or a recovery meanwhile asks for the same |

`phoenix_ecto` is a new test dependency. `GZ107` is gone, because nothing is left for a later phase to deliver,
and `GZ112` and `GZ418` are new.

## Where the design was wrong or underspecified

- **7.5, hidden inputs in the companion form.** Above.
- **7.5, "submit locking is LiveView's own code".** Not for controls in an ignored element.
- **7.5, "in flight".** The loading class does not cover a change that LiveView still debounces.
- **7.5, lists.** AshPhoenix reads `_sort_<name>` as each row's new position, the inverse of `cast_assoc/3`'s
  `sort_param`. Ecto keeps a new order of a `has_many` only with a position. An emptied list needs an empty drop
  param (Ecto) or `_touched` (AshPhoenix).
- **7.5, external controls.** They can be outside the island too, in a `<Portal>`.
- **6.2, Ash.** An unloaded relationship cannot be detected through `Phoenix.HTML.FormData`: AshPhoenix gives no
  nested forms and `nil` as the value, so the list is empty. Ecto raises with the preload to add. What raises for
  Ash is a nested form that the source has not configured, and a relationship declared as a control.
- **6.2.** `AshPhoenix` accepts `[""]` for an array and drops it, so an empty multi-select can be sent.
- **9.6.** `LiveViewTest` sees the companion form without the controls, so a test sends params with
  `render_change(view, event, params)`.

## What the suite pins, and the failures planted in it

Each was planted in Chromium, turned the suite red, and was removed.

| Group | Plant | What failed |
|---|---|---|
| Typing and `_target` | A change sent from another input | "typing validates through phx-change": `_target` was `id` and `_form_type`, not `email` |
| Errors | Errors sent for unused inputs | "errors show for touched fields only", "an invalid submit", and two `form_test.exs` tests |
| Late replies | A reply applied while a newer change is unanswered | "a late reply never takes back what was typed": `xaom!` |
| Focus | The focused control is not protected | "a server value replaces the control's, except in the focused one" |
| Nested forms | No structural hidden inputs | The list tests of both sources |
| Controls | No hidden input for a box, radio or multi-select with nothing chosen | "every kind of control round-trips" |
| Submit | The button is never disabled | "the submit button is disabled" |
| Reconnect | `phx-auto-recover="ignore"` on the companion form | "a rejoin recovers the form" |
| Write-only | The value is sent back | "nothing secret reaches the browser", and a `form_test.exs` test |
| Secrets | The form's `data` in the prop | Both of those, and all of `form_secrets_test.exs` |
| Uploads | `dropTarget()` names no input | "files are picked, dropped and added" |
| Server rendering | No `value` or `checked` while the server renders | "text typed before the island hydrates is kept" |
| Dialogs | Only controls inside the island are written | "a control in a dialog outside the island": `""` |

Solid's development build found what the production build hides: an effect that read reactive props in its
callback (`forms.spec.ts`, "a form works without a warning in development").

## Private or fragile dependencies added

| Dependency | Guard |
|---|---|
| LiveView finds external controls by `form=` for changes, `_unused_` and recovery | `spike-forms.spec.ts` |
| LiveView skips `phx-update="ignore"` when it disables a submitted form, so the runtime does it | `spike-forms.spec.ts`, "a submit marks the form"; `forms.spec.ts`, "the submit button is disabled" |
| `data-phx-ref-loading` on the form, which numbers each push. It is private | `forms.spec.ts`, "a server value replaces the control's" and "a control in a dialog", both red when no push is seen |
| `phx-change-loading` and `phx-submit-loading` on the form while a push is unanswered (documented) | `forms.spec.ts`, "a late reply" |
| LiveView sends the change that an `input` event from a hidden control starts, synchronously | `forms.spec.ts`, the list tests |
| LiveView focuses the control again after a submit's reply | `forms.spec.ts`, "Enter submits" |
| The id of a `live_file_input` is the upload's ref | `uploads.spec.ts`, "files are picked" |
| LiveView prevents the default of `dragover`, so that a drop arrives | `uploads.spec.ts`, "files are picked, dropped and added", in all engines |
| `form.impl` is `Phoenix.HTML.FormData.AshPhoenix.Form` for an AshPhoenix form (the field is documented) | `form_test.exs`, "names AshPhoenix's params for rows" |
| AshPhoenix reads `_add_`, `_drop_` and `_sort_` params, `_sort_` as new positions, and keeps a list empty through `_touched` | `spike-forms.spec.ts`; `forms.spec.ts`, the list tests |
| `phoenix_ecto` raises for an unloaded association in `to_form/4`, and gives `NotLoaded` as its value | `form_test.exs`, "an association that was not preloaded raises" |
| `AshPhoenix.Form` gives `params` as a map for `used_input?/1` | `form_test.exs`, the Ash tests |

## Lint exceptions

No rule was turned off or changed. Four new line suppressions of `typescript/no-unsafe-type-assertion`, each
where a test reads JSON that its own page wrote: `test/browser/forms.spec.ts`, `test/browser/uploads.spec.ts`,
`test/browser/spike-forms.spec.ts` and `test/support/assets/js/spikes.ts`.

## Not covered by a test

- A form or an upload inside a LiveComponent: `phx-target` on the companion form, and `add` with `uploadTo`.
- A list inside a row of a list, in Elixir or in a browser. The code is the same walk and the same client.
- A nested form of a union in a browser. `form_test.exs` covers its encoding.
- A custom `Gizzard.Type` as a form field. Its TypeScript type, if an object, would be read as a nested form by
  `FieldPath`.
- `datetime-local` and `time` controls, and `dirty()` after an invalid submit.
- Two islands with forms on one page.
- External uploaders, writers and their errors; `too_many_files` for an auto upload.
- A Solid `<Portal>` that closes while its debounced change waits.
- Input composition (IME), Safari itself and mobile browsers. The WebKit run uses Playwright's build.
- The cost of the body observer on a large page. It runs once per mutation batch and reads only the form's
  controls.

## Open risks for phase 7

- **The installer** must add `config :gizzard, :translate_error`, pointing at `CoreComponents.translate_error/1`.
- **The usage rules** should say: spread `input()` on every control; no `phx-disable-with` in an island; load what
  the shape names (AshPhoenix is silent); a `has_many` needs a position to keep an order; keep error text from
  moving the button under a click (a reply that removes a line between press and release loses the click, in any
  LiveView page).
- **The generator** could write a form island from an Ecto schema or an Ash action.
- **`mix gizzard.doctor`** could check that `_sort`/`_drop` param names match `cast_assoc`'s, which fail silently
  otherwise.
