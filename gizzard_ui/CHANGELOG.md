# Changelog

This project follows [Semantic Versioning](https://semver.org).

## 0.1.0-alpha.2 (2026-12-29)

- The components look right without Tailwind: labels and errors take their styles from UI SDK. Before, errors were not
  red, and one that appeared moved the buttons below it.
- What `mix gizzard_ui.add` prints for `assets/css/app.css` without Tailwind also works beside a CSS reset.
- The chosen option of a select and a combobox has one check mark, not two.

To get the changes in components that you already have, run `mix gizzard_ui.add` again with `--force`, which overwrites
your own changes to them.

## 0.1.0-alpha.1 (2026-12-28)

- `mix gizzard_ui.add` copies a select, a combobox and a dialog into an application, for UI SDK 0.1.0-beta.26.
