# Phase 6 notes

Phase 6 built forms and uploads: `{:form, shape}` props, `createForm`, `:upload` props and `createUpload`, for
Ecto changesets, plain maps and AshPhoenix forms.

After "Fields that the server cannot show", `devenv shell -- mix test.all` passed with 408 Elixir tests, 328 browser
tests in each of Chromium, Firefox and WebKit, lint and format. `GIZZARD_LIVE_VIEW=main` last passed after the review
fixes, before that section, against LiveView's `main` at `a2024fb5` (`1.3.0-dev`).

## The spikes

`test/browser/spike-forms.spec.ts` kept them until 0.1.0-alpha.5, on the pages of `test/support/live/spike_live.ex`, with no code of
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
| 3.4 | `field()` and `list()` also have `available()` | So that a component can hide what the user may not see |
| 3.4 | `createForm` also has `list().errors()`, and `input()` takes `type`, `value` and `debounce` | A checkbox or radio cannot be told from a text input otherwise |
| 3.4 | `createUpload().add` uses `uploadTo` with the island's `phx-target`; cancelling is the application's event | As the brief asks |
| 6.2 | The wire also holds `ref` (the companion form's DOM id), `hidden`, `forms` (nested single forms), and on a list `add`, `sort`, `drop`, `order` and `errors` | The client needs the param names, and they differ between Ecto and AshPhoenix |
| 6.2 | A value is the text a control holds, a boolean or a list of texts | So that invalid text survives, and one rule covers every type |
| 7.5 | **The structural hidden inputs are rendered by `createForm` from the prop, not by the companion form** | The spike above: the companion form is locked while a change is unanswered |
| 7.5 | The companion form is a plain `<form id="gz:<id>:_form">`, not `<.form for={@form}>` | An island with uploads alone has no form, and `<id>-form` can be another island's id (phase 4, finding 8) |
| 7.5 | The runtime writes values into the controls; `value` and `checked` are attributes only while the server renders | A controlled `value` attribute erases a number input's "1e", cannot select a multi-select's options, and would overwrite text typed before hydration |
| 7.5 | Debounce is 300 ms for every control but a checkbox or radio, which send at once | A click that waits 300 ms feels broken; a select waits, because `input()` cannot tell it from a text input |
| 6.2, 7.5 | Each form and row has a `key`, and drafts and rows are kept by it: see "The draft rule" | DOM ids say only where a field is, and another record's form or row has the same ones |
| 6.2 | `form.data` is looked into for two things, and no value of it is sent or printed: which struct it is, for the `key`, and, in an AshPhoenix form that does not create a record, whether a field that the shape declares (or the relationship that its nested form manages) is `%Ash.ForbiddenField{}` or `%Ash.NotLoaded{}`. **Only the name of that struct is read, never a field of it**: `original_value` can hold the secret. `%Ash.Union{}` and AshPhoenix's `WrappedValue` are opened to reach the record in them | Two records of different schemas can have one id. AshPhoenix shows both markers as empty, and a submit of what is empty overwrote or deleted what is stored: see "Fields that the server cannot show" |
| 7.5 | A submit button is disabled and the text controls are read-only while a submit is unanswered | LiveView skips ignored elements when it locks a form, and with uploads it reads the form only after them |
| 6.2 | A write-only field has `held`: whether the form's params still have a value for it | The server has no value to replace the draft with, so it says when there is none any more |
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
  nested forms and `nil` as the value, so the list is empty. Ecto raises with the preload to add. So Gizzard looks
  for `%Ash.NotLoaded{}` in `form.data`, and raises too. See "Review fixes", finding 7.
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
| LiveView makes a `new FormData(form)` each time it sends the form, so the browser's `formdata` event says what a push carried | The same two, and `form-drafts.spec.ts`, "a submit that an upload blocks" |
| Its debounce also makes one, in a `submit` listener on the form itself, before LiveView's own listener on the window. That one is ignored | `form-drafts.spec.ts`, "a submit that an upload blocks" |
| `phx-submit-loading` is taken away without a send when an upload blocks a submit, and by the patch after a crash | `form-drafts.spec.ts`, "a submit that an upload blocks" and the two about crashes |
| `disconnected()` of a hook runs before the rejoin is applied, also when the LiveView crashes | `form-drafts.spec.ts`, "a change that crashes the LiveView, and its recovery too" |
| LiveView recovers a form with what was clicked while the page was away, before `reconnected()` | `form-drafts.spec.ts`, "a row that is added while the page is away" |
| `uploadTo` takes the companion form as its target | `form-places.spec.ts`, the upload tests |
| `Plug.CSRFProtection` keeps the endpoint's secret in the process dictionary, under `:plug_csrf_token_per_host`. It is private. Without it, a secret of the VM's is used | `form_test.exs`, "takes the endpoint's secret" |
| `__schema__(:primary_key)` of an Ash resource names its primary key, as an Ecto schema's does | `form_test.exs`, the hidden inputs of an AshPhoenix form's rows |
| `form_keys` of an `AshPhoenix.Form` holds `:managed_relationship`, and `:data` only where existing records are shown | `form_test.exs`, "a relationship that was not loaded raises" and the two after it |
| `phx-change-loading` and `phx-submit-loading` on the form while a push is unanswered (documented) | `forms.spec.ts`, "a late reply" |
| LiveView sends the change that an `input` event from a hidden control starts, synchronously | `forms.spec.ts`, the list tests |
| LiveView focuses the control again after a submit's reply | `forms.spec.ts`, "Enter submits" |
| The id of a `live_file_input` is the upload's ref | `uploads.spec.ts`, "files are picked" |
| LiveView prevents the default of `dragover`, so that a drop arrives | `uploads.spec.ts`, "files are picked, dropped and added", in all engines |
| `form.impl` is `Phoenix.HTML.FormData.AshPhoenix.Form` for an AshPhoenix form (the field is documented) | `form_test.exs`, "names AshPhoenix's params for rows" |
| AshPhoenix reads `_add_`, `_drop_` and `_sort_` params, `_sort_` as new positions, and keeps a list empty through `_touched` | `spike-forms.spec.ts`; `forms.spec.ts`, the list tests |
| `phoenix_ecto` raises for an unloaded association in `to_form/4`, and gives `NotLoaded` as its value | `form_test.exs`, "an association that was not preloaded raises" |
| `AshPhoenix.Form` gives `params` as a map for `used_input?/1` | `form_test.exs`, the Ash tests |
| A form of AshPhoenix keeps Ash's `%Ash.ForbiddenField{}` and `%Ash.NotLoaded{}` in its `data`, has a `type`, and wraps the member of a union in `%Ash.Union{}` or `AshPhoenix.Form.WrappedValue` | `form_unavailable_test.exs` |

## Lint exceptions

No rule was turned off or changed. Four new line suppressions of `typescript/no-unsafe-type-assertion`, each
where a test reads JSON that its own page wrote: `test/browser/forms.spec.ts`, `test/browser/uploads.spec.ts`,
`test/browser/spike-forms.spec.ts` and `test/support/assets/js/spikes.ts`.

## Not covered by a test

- A nested form of a union in a browser. `form_test.exs` covers its encoding.
- A custom `Gizzard.Type` as a form field. Its TypeScript type, if an object, would be read as a nested form by
  `FieldPath`.
- `datetime-local` and `time` controls, and `dirty()` after an invalid submit.
- A group of checkboxes for one list field, of which some are disabled. The radio group's test covers the same code.
- A change that is unanswered when the server assigns another record's form. The server then validates it against the
  new record, as in any LiveView, and sends the text back as that record's params.
- What is typed after a new row or a new record is saved, before its answer: it is dropped, as the rule says.
- A composite primary key, and two nodes that agree on a `key`. The key is tested between processes with one secret.
- External uploaders, writers and their errors; `too_many_files` for an auto upload.
- A Solid `<Portal>` that closes while its debounced change waits.
- Input composition (IME), Safari itself and mobile browsers. The WebKit run uses Playwright's build.
- The cost of the body observer on a large page. It runs once per mutation batch and reads only the form's
  controls.

## Review fixes

An independent review of the branch found 11 defects. All of them reproduced in the test application, against an Ecto
changeset and an AshPhoenix form, before any was fixed. The browser tests run in all three engines.

### The draft rule

A draft is what the user typed and the server has not replaced. **It belongs to the field of one record, not to a
place on the page.** The server gives each form and row a `key`: a digest of its struct and primary key, of what it is
nested in, and of the endpoint's secret. Without a primary key, its place stands in for one: the form's `id`, or the
row's persistent id.

| What happens | What becomes of the drafts |
|---|---|
| The server assigns another record's form | All are dropped, in the focused control and in write-only fields too |
| A row keeps its place or persistent id, and its primary key changes | They stay with the record: they go where its row is now, or are dropped if it has none. The row's elements and the focus go with it |
| A record or a row is saved for the first time | It gets another key, so what was not sent yet is dropped |
| The server sends a form while nothing is unanswered | The form replaces them. Kept are: what was not sent, the focused control's, and a write-only value while the form's params have it (`held`) |
| A change is answered without a form | Kept. The server has said nothing about them |
| A submit is answered | As above, but the focused control's is replaced too. This also holds when the handler assigned no form, because a fresh form that is equal to the last one looks the same |
| A submit is refused with a form | The form has what was typed, and `held` keeps the write-only values |
| An upload blocks a submit | Kept. LiveView never sent it |
| The LiveView crashes, or the connection is lost | Kept, and all count as not sent, because the process that had them is gone. LiveView's recovery sends them again |
| `reset()` | All are dropped, sent or not |

Each row has a test in `form-drafts.spec.ts` or `forms.spec.ts`, but for the first save, whose key is tested in
`form_test.exs`.

**The digest takes a secret** because a digest of a small integer tells it to whoever tries them all. The secret must
be the same for the server render, the join and a rejoin to another machine, or typed text would be lost there.

**When recovery meets another record.** If a rejoin shows another record, LiveView's own recovery has already sent the
controls' text to it, as for any form. Write-only values are then dropped, but the other text comes back as the new
record's params.

### The findings

| Finding | The fix | The test |
|---|---|---|
| 1. A disabled checkbox, radio group or multi-select was overwritten | A disabled control gets no hidden "nothing", and the hidden inputs follow `disabled`. In a group that is disabled in part, the fixed choice is sent in place of "nothing" | `form-controls.spec.ts`, "a disabled control is left as it is" and "the choice that is disabled in a radio group" |
| 2. A password reached another record | The rule above | `form-drafts.spec.ts`, "a server that puts another record in the form" and "a rejoin keeps a write-only value" |
| 3. A submit that no handler got counted as a success | A submit counts as answered only if LiveView sent it and the connection held | "a submit that an upload blocks", "a submit that crashes", "a change that crashes" and "a submit that is refused" |
| 4. One row's text was saved to another row's record | The rule above. `<For>` also keeps a row's elements by record | "what was typed in a row stays with its record" and "a write-only value typed in a row" |
| 5. The record's own primary key was sent | The root form has the structural hidden fields alone. The two tests that asserted the leak now refuse it | `form_test.exs`, "has the hidden inputs that the source needs" and "sends the declared fields, nested forms" |
| 6. Quick list operations moved the wrong row | `move` finds the row by record when it is called, and moves it past as many rows as it was moved past on the page, less those that are gone. A place outside the list does nothing | "two quick clicks", "a quick move after a removal" and "a move to a place outside the list" |
| 7. An unloaded Ash relationship could delete records | The encoder raises the "not loaded" error, which names the relationship, also when the argument has another name | `form_test.exs`, "a relationship that was not loaded raises", which also runs the destructive submit, and the two after it |
| 8. Text that is no number could not be cleared | It stays only while the server's value is empty too and the user's text was not dropped | `form-controls.spec.ts`, "text that is no number" |
| 9. A row added before the first join got stuck | Operations wait for the join | "a row that is added before the join" |
| 10. A server-rendered multi-select showed nothing chosen | It gets the list | `form-controls.spec.ts`, "a server-rendered multi-select" |
| 11. `GZ417` did not cover forms | It does | `slots.spec.ts`, "an island with a form that is itself a row" |
| The lead's gap: nothing asserted that an application's own hidden field stays on the server | None was needed for a map. For Ecto and AshPhoenix it was sent, and is not any more | `form_test.exs`, "an application's own hidden fields are not sent" for each source; `form_secrets_test.exs`; `form-places.spec.ts`; the "SECRET" checks of `forms.spec.ts` |

Finding 6 differs from what the review suggests. To resolve both places to rows would still put a row that is moved up
twice back where it was, because the second click names the row that it has already passed.

What finding 7 does not raise for: a nested form that only adds (`type: :create`), which AshPhoenix gives no `:data`,
and a new record. An Ecto association that is not preloaded raised already, single or many, and so does AshPhoenix for
an embedded attribute that was not selected. **It raises without need** when a `relationship_fetcher` of the
application's own read the records and found none: load the relationship then.

### What the added pages found

- **A form and an upload in a LiveComponent, and three islands with forms on one page** (`form-places.spec.ts`): one
  defect. `createUpload().add` of an island in a LiveView gave the files to nobody when a component in that LiveView
  had an upload of the same name, and LiveView logged "duplicate live file inputs". It now names the island's own form.
- **A list inside a row of a list** (`forms.spec.ts`): no defect.
- **A form of plain params** (`form_secrets_test.exs`): one defect. A row whose params lacked a declared field raised
  `BadMapError` when the page rendered. The field is now empty.

### Failures planted in the fixes

| Plant | What failed |
|---|---|
| The filter of the hidden fields is removed (the lead's plant) | The secrets tests of the three sources, "an application's own hidden fields", and six browser tests, each because `SECRET-hidden` was found |
| The mutation observer does not watch `disabled` | The two tests of disabled controls |
| `GZ417` does not look for a form | "an island with a form that is itself a row" |
| A lost connection leaves the drafts as sent | "a change that crashes the LiveView, and its recovery too": `a@b.c` in place of what was typed |

### Found, and not changed

- **A write-only field that is left empty is submitted empty.** If it is an attribute that the action accepts, and not
  an argument, the submit writes `nil` over the stored value, whether or not the actor may see it. So a secret should
  be an argument (or a virtual field) whose change ignores an empty value, as in the README.
- **Ash returns a record from an update without the field policies of its embedded resources.** A form that is made
  from that record sends the hidden field of a nested form. Read the record again as the actor, as `StaffLive` does.
- **A `mount` that makes up the id of a new record** gives it another one at each mount, so text that was typed before
  the join is dropped. Make the id when the record is saved.

## Fields that the server cannot show

The review left one risk: a field that the actor may not see, or that was not read, was an empty control, and a submit
of it could overwrite what is stored. Each case was run before anything was changed.

| Case | Was it overwritten? |
|---|---|
| Ash, hidden by a field policy | **Yes, for a checkbox (`false`), a multi-select (`[]`) and a string with `allow_empty?: true` (`""`)**, also in embedded forms and rows. A clerk who changed only a name did this in the three browsers. Other text was not: Ash reads both the empty text and its marker as `nil`, and drops a change from `nil` to `nil` |
| Ash, not selected | **Yes, for the same three kinds**, and for the same reason |
| Ash, a whole embedded value or list hidden | No. AshPhoenix makes a form of the marker itself, and Ash refuses each submit that has a param of it, or raises. So the form could not be used at all |
| Ash, a relationship that is a marker (`allow_forbidden_field?`) | No. AshPhoenix raises when the application builds the form |
| Ecto, left out by `select:` | Not for text: `nil` to `nil` is no change. **Yes for a list or a box whose schema has no default** |

`only_touched?` and the `_unused_` markers protect nothing here: a browser sends every control, and Ash gets every
param that is not a marker.

**The rule: a field whose stored value the server cannot show is not sent as an empty value, and is not submitted.**

- **Hidden by a field policy:** the field is sent as `unavailable: true` without a `value`, whatever the params have
  for it, and an error of it loses its `value` variable. A nested form or a list is `null`, with none of its hidden
  inputs. `input()` gives a disabled control *without a name*, so that a component that writes `disabled={busy()}`
  after the spread submits nothing either. Nothing is added for "nothing chosen", and what was typed or shown before
  the field became hidden is dropped. This holds for a write-only field too: take an argument if the actor may set
  what they may not see.
- **Not selected: it raises the "not loaded" error**, as an unloaded relationship, an unloaded association and an
  unread field of a prop do. Every user would get the disabled control, so it would be a mistake of the developer's
  that looks like a permission. Both keep the stored value. `load: [:name]`, which the message says, also reads an
  attribute. It does not raise when the params have a value (an argument can have the name of an unloaded
  relationship), or for a write-only field, whose empty control is right.
- **A form that creates a record** has nothing stored, and is as it was.
- **Ecto: nothing was changed.** The struct has the schema's default and no sign that the field was not read, so it
  cannot be told from a field that is empty. The README says so. To send no "nothing chosen" for a box whose value
  is `nil` would break the ordinary nullable boolean.

`form_unavailable_test.exs` submits what a browser would send for the encoded form, and `form-unavailable.spec.ts` does
it in the three browsers. The old behaviour was planted twice, and removed:

| Plant | What failed |
|---|---|
| The encoder does not look for the markers | Six tests of `form_unavailable_test.exs`, two of `form_test.exs` and all four of `form-unavailable.spec.ts` |
| An unavailable control keeps its name | All four of `form-unavailable.spec.ts`: `motto` and `remote` were overwritten by the controls that the component enables |

A first version left the control of a nested form that is not there without its field. When the form became hidden, the
control still showed the last value. The test of a field that becomes hidden found it.

The type of `value()` does not say that the field can be unavailable: it gives `""`, or `[]` for a list, and so `""`
for a box, whose type is `boolean`. The type of the prop's field does say it.

## Controls that are not native

Added after phase 7. A component library's select, a switch made of a `<button>` or an editor has no control that
`input()` can be spread on. `hidden()`, `control()` and `set()` of a field serve them, and `createControl` serves an
island that is one field of a HEEx form. Nothing here knows a library: the tests use plain buttons and a
`contenteditable` element.

| Decision | Why |
|---|---|
| A `<select hidden>` carries the value, and not `<input type="hidden">` | LiveView never marks a hidden input as `_unused_`, so a field that nobody has used would show its error. A `<select>` also holds a list |
| The `hidden` attribute, and no inline style | A strict `style-src` refuses a style attribute |
| `set()` keeps the value itself as the draft | Read back from the carrier, a boolean would be a text, and `dirty()` would be wrong |
| `set()` throws `GZ419` without a carrier in the page | The choice would show and never be submitted |
| The server's value does not replace the field while the user edits text inside the element of `control()`. A focused button does not count | It is the rule of the native controls, where a focused text is kept and a focused checkbox is not |
| `createControl` refuses a list that can be `null` in its types | `null` does not say that the field takes several values, and all but the last would be lost |
| `createControl` follows a `reset` event of its form | The browser resets only native controls, so the island would show one value and submit another |

An independent review found six defects, each reproduced before it was fixed: the focused editor, the `null` list, a
carrier that was taken away, a cancelled reset, two behaviours without a test, and the first of these limits, which the
guide now states:

- An island that appears in a HEEx form later is not in the form until its code has loaded, so a change of another field
  comes without it.
- A server that refuses a choice by assigning the value that the island already had sends nothing, so the choice stays.
- `createControl` does not protect text that the user is editing.
- Like a native select, a control is not locked while a submit is unanswered.

## Open risks for phase 7

- **The installer** must add `config :gizzard, :translate_error`, pointing at `CoreComponents.translate_error/1`.
- **The usage rules** should say: spread `input()` on every control; no `phx-disable-with` in an island; load what
  the shape names; give an embedded resource a public primary key; a `has_many` needs a position to keep an order; answer a
  submit by assigning a form; keep error text from
  moving the button under a click (a reply that removes a line between press and release loses the click, in any
  LiveView page); after a save, read the record again as the actor; do not declare a stored attribute write-only.
- **The generator** could write a form island from an Ecto schema or an Ash action.
- **`mix gizzard.doctor`** could check that `_sort`/`_drop` param names match `cast_assoc`'s, which fail silently
  otherwise.
