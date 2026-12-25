# Only declared fields leave the server

A struct's fields reach the browser only where the island's declaration names them. Private Ash attributes, fields a policy forbids, and the actor held inside an Ash page never appear in the HTML or on the WebSocket.

## Sub-features

- `encode-ash-record` sends a resource's public attributes and the declared calculations and aggregates.
- `encode-forbidden` sends `null` for a field that a field policy forbids.
- `encode-page` sends an Ash page without its `rerun` field, which holds the actor.
- `encode-error` raises `Gizzard.EncodeError` with a path, and without the struct's contents, for a value the declaration does not allow.

## How to get to it (user POV)

- Open `/ash`: a `PersonCard` island fed with one record, a list and a page. The record has secrets in a private attribute, a forbidden attribute, an embedded resource and the actor; each secret's value starts with `SECRET`. The component prints every prop it receives.
- Open `/ssr/ash`: the same island, server-rendered, so the server's HTML is checked too.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Nothing secret arrives.** Run `node .agents/skills/verify/scripts/drive.mjs /ash --name encode-ash --absent SECRET --click '#rename' --expect '#person_card h4=Bea' --absent SECRET`. The run passes. In the props, `salary` is `null`, `address.street` is `null`, and there is no `internal_note` or `door_code` key.
- **Server-rendered too.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/ash --name encode-ash-ssr --absent SECRET`, and `curl -s http://127.0.0.1:4747/ssr/ash | grep -c SECRET`, which prints 0.
- **The check can fail.** Run `node .agents/skills/verify/scripts/drive.mjs /ash --name encode-control --absent Oslo`. It fails with "found in the document", because the city is a declared field.
- **Errors.** `devenv shell -- mix test test/gizzard/encode_struct_test.exs test/gizzard/encode_secrets_test.exs` covers `encode-error`. No page triggers an `EncodeError`, because it would crash the LiveView.

## Gotchas

- `--absent` only proves absence for values you know to search for. The property test in `test/gizzard/encode_secrets_test.exs` places a secret in every undeclared field; run it when you change the encoder.
- A keyset page's cursors hold the sort values. Sorting by a private attribute would expose it. The test page uses an offset page.
- A forbidden field arrives as `null`, the same as a field that really is `nil`.
- `push_event` payloads written by an application do not pass through Gizzard's encoder. Pushes are not built yet.
