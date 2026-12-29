# Forms and uploads in islands

Declare `{:form, shape}` and `:upload` attributes, pass `phx-change` and `phx-submit` as for `<.form>`, and render
the controls with `createForm`. The handlers are those of a HEEx form.

<!-- code: ../examples/demo/assets/solid/Signup.tsx#field -->
```tsx
<label for={email.id}>Email</label>
<input type="email" class="input" {...email.input()} />
<p id={email.errorId} class="text-error">
  {email.errors().join(", ")}
</p>
```
<!-- /code -->

- **Spread `input()` on every native control.** It names the control, joins it to the form and keeps what was typed.
- For a control that is not native, such as a component library's, do not write a hidden input by hand. Render
  `<select {...field.hidden()} />`, spread `field.control()` on the element that the user operates, show `field.value()`
  and call `field.set(value)`. For an island that is one field of a HEEx `<.form>`, use
  `createControl(() => ({ name: props.name, value: props.value }))`.
- The shape names every field that leaves the server. Load every association that it names, and do not leave one
  out of a `select:`.
- Answer a submit by assigning a form: `submit()` has no reply. Assign a new form to empty it.
- A `has_many` keeps a new order only if its rows record a position (`cast_assoc/3`). Name the params
  `<field>_sort` and `<field>_drop`.
- Do not declare a stored attribute `{:write_only, type}`: left empty, it submits empty. Use an argument.
- Give an embedded Ash resource a public primary key when the shape does not name all of it.
- Translate errors with `config :gizzard, :translate_error`.
- Keep error text from moving the submit button under a click.

<!-- code: ../examples/demo/assets/solid/Signup.tsx#list -->
```tsx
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
```
<!-- /code -->
