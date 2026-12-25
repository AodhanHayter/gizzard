# Phase 6 notes

Phase 6 built forms and uploads: `{:form, shape}` props, `createForm`, `:upload` props and `createUpload`, for
Ecto changesets, plain maps and AshPhoenix forms.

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
