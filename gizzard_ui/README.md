# Gizzard UI

Copies components into a Phoenix application that uses [Gizzard](https://hexdocs.pm/gizzard): a select, a combobox and
a dialog, built with [UI SDK](https://ui-sdk.dev). You use them from HEEx or from Solid, and their code is yours to
change.

> **Alpha.** UI SDK is in beta too, so the versions of its npm packages are exact.

## Install

[Install Gizzard](https://hexdocs.pm/gizzard/getting-started.html) 0.1.0-alpha.4 or later first. Then add this package
to `deps` in `mix.exs`. It is only needed in development, because it copies code:

```elixir
{:gizzard_ui, "~> 0.1.0-alpha.2", only: :dev, runtime: false}
```

## Add components

```sh
mix deps.get
mix gizzard_ui.add select combobox dialog
```

This writes `lib/my_app_web/components/ui/` and files in `assets/solid/`, imports the components in
`lib/my_app_web.ex` and the stylesheets in `assets/css/app.css`, and installs `@ui-sdk/core` and `@ui-sdk/solid`. Where
it cannot change a file, it prints what to add.

The components do not need Tailwind. Without it, you add the two stylesheets to `assets/css/app.css` yourself, as the
task prints them.

Run it again to add another component. It keeps every file that you changed, unless you pass `--force`.

## Use them

`options` is a list of maps with a `value` and a `label`, and the handlers are those of any form:

```heex
<.form for={@form} phx-change="validate" phx-submit="save">
  <.select_field field={@form[:plan]} label="Plan" options={@plans} />
  <.combobox_field field={@form[:city]} label="City" options={@cities} />
</.form>

<.ui_dialog open={@adding} title="Add a guest" on_close="close">
  Any HEEx, which LiveView keeps updating.
</.ui_dialog>
```

The dialog is open while `open` is true. Assign false when `on_close` tells you that the user closed it.

In an island of your own, use the parts in `assets/solid/ui/`, such as `OptionSelect`, with the fields of `createForm`.
Gizzard's [guide to UI SDK](https://hexdocs.pm/gizzard/ui-sdk.html) shows how, and has a combobox that searches on the
server.

## Remove it

Take the dependency out of `mix.exs`. The components stay, and need only Gizzard and the npm packages of UI SDK.

## Licence

MIT. See [LICENSE](LICENSE).
