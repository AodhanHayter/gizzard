# A form whose controls Solid renders

`createForm` renders the fields of a `{:form, shape}` prop. LiveView owns the `<form>`, hidden, beside the island; the controls join it by their `form` attribute, so changes, submits and recovery are LiveView's.

## Sub-features

- `form-change` sends `phx-change` with `_target` after a debounce; errors show for used fields, and invalid text stays.
- `form-rows` adds, moves and removes rows of a nested list, one round trip each.
- `form-submit` submits with Enter or the button; the server's new form replaces the drafts.
- `form-controls` round-trips checkboxes, radios, selects, multi-selects, textareas, numbers and dates.
- `form-write-only` submits a password and never receives it back.
- `form-records` keeps what was typed with the record it was typed for: another record's form and a row in front get none of it.
- `form-rejoin` recovers the form from what the controls hold.
- `form-custom` takes controls that are not native, in `createForm` and, with `createControl`, in a HEEx form.
- `form-ssr` hydrates a server-rendered form that is usable before the join.

## How to get to it (user POV)

- Open `/checkout?source=ecto` or `/checkout?source=ash`: one `#checkout` island over an Ecto changeset or an AshPhoenix form. Server state and the last params are in `#server`, as JSON.
- Controls are named as Phoenix names them: `[name="f[email]"]`, `[name="f[address][city]"]`, rows in `fieldset.line` with `input.name` and `input.qty`. `#add-line`, `.remove`, `.up`, `.front`, `#submit`, `#reset`, `#state`. `#poke`, `#insert` and `#other` are changes that the user did not make: new values, a fresh form with a line in front, and the form of another record. `.pin` in a row is write-only, `.add-part` adds to a list inside the row, and `#lock` disables the checkbox, the radios and the tags.
- `/form-places` has three islands with a form: `#contact-page` in the LiveView, `#contact-left` and `#contact-right` in LiveComponents. Each has its server state in `#server-<place>`.
- Errors are in the element with the id `f_<field>_error`.
- `/checkout?controls=custom` is the same form with buttons as its controls, and `/controls` is a HEEx form of which two fields are islands: `#picker` and `#tag_picker`. `#server` there has the last change and the last submit.
- Open `/ssr/checkout?source=ecto` for the server-rendered page.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0. Quote selectors for the shell. A hidden input can share a control's name, so name the element: `input[type="checkbox"][name="f[express]"]`. A step splits its value at the first `=` outside `[...]`, so write `:nth-of-type(2)`, not `>> nth=1`.

- **Change and errors.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name form-change --fill 'input[name="f[email]"]=' --type 'input[name="f[email]"]=nope' --expect '#f_email_error=must have an @' --value 'input[name="f[email]"]=nope' --expect '#f_note_error='`.
- **Rows.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ash' --name form-rows --click '#add-line' --expect '#state=valid:false dirty:true pending:false' --click 'fieldset.line:nth-of-type(2) .front' --value 'fieldset.line:nth-of-type(1) input.name=pear' --click 'fieldset.line:nth-of-type(3) .remove' --value 'fieldset.line:nth-of-type(2) input.name=apple'`.
- **Controls and submit.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name form-submit --click 'input[type="checkbox"][name="f[express]"]' --click 'input[value="m"]' --fill 'textarea[name="f[note]"]=hello' --expect '#state=valid:true dirty:true pending:false' --click '#submit' --expect '#state=valid:true dirty:false pending:false' --value 'textarea[name="f[note]"]=hello'`. The save is in `#server` with `"express":true` and `"size":"m"`.
- **Write-only and secrets.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ash' --name form-write-only --fill 'input[name="f[password]"]=hunter2' --click '#submit' --absent hunter2 --absent SECRET`. `"password_length":7` is in `#server`.
- **Another record.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name form-records --fill 'input[type="password"][name="f[password]"]=hunter2' --fill 'fieldset.line:nth-of-type(1) .pin=1234' --click '#other' --value 'input[name="f[email]"]=other@b.c' --value 'input[name="f[password]"]=' --value 'fieldset.line:nth-of-type(1) .pin='`.
- **Rejoin.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto&key=rejoin' --name form-rejoin --fill 'input[name="f[email]"]=kept@b.c' --disconnect --connect --value 'input[name="f[email]"]=kept@b.c'`.
- **Custom controls.** Run `node .agents/skills/verify/scripts/drive.mjs '/controls' --name form-custom --click '#picker [role=radio]:nth-of-type(2)' --click '#save'`. `"saved"` in `#server` has `"color":"green"`, and the first radio is checked again.
- **Server-rendered.** Run `node .agents/skills/verify/scripts/drive.mjs '/ssr/checkout?source=ecto' --name form-ssr --value 'input[name="f[email]"]=a@b.c' --value 'fieldset.line:nth-of-type(1) input.name=apple' --absent SECRET`.

## Gotchas

- `drive.mjs` waits for clicks and submits, not for a debounced change. Follow a `--type` or `--fill` with an `--expect` or `--value` on what the server should change.
- That a late reply never overwrites typing, and what a browser does before hydration, are proven by `test/browser/forms.spec.ts`, which `drive.mjs` cannot do.
- `?key=` makes a rejoin read the same record, as an application reads its database.
