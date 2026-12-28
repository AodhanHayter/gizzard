# The example application shows every feature

`examples/demo` is a Phoenix application that the installer set up and that uses every feature: props, events with
an optimistic update, replies, pushes, a stream, slots, forms with Ecto and AshPhoenix, an upload, links and server
rendering under a strict Content-Security-Policy. The guides and usage rules take their code from it.

## Driving it

Preconditions: ports 4760 and 5176 are free.

```sh
.agents/skills/verify/scripts/example.sh start
d=.agents/skills/verify/scripts/drive.mjs
b="--base http://localhost:4760"
node $d /shop $b --name ex-shop --click '#cart li:first-child button:nth-of-type(1)' --expect '#cart [role=status]=Now 3'
node $d /panel $b --name ex-panel --click '#panel .btn[phx-click=add]' --expect '#panel p=1 orders'
node $d /signup $b --name ex-signup --type '#signup input[type=email]=a@b.c' --choose '#signup .border .btn=cat.png:10' --click '#signup button[type=submit]' --expect '#saved=Saved a@b.c with cat.png'
node $d /feed $b --name ex-feed --fill 'input[name=text]=Hello' --click '#say button' --expect '#feed li:first-child=Hello'
.agents/skills/verify/scripts/example.sh stop
```

## Gotchas

- `mix test.example` compiles, type-checks, runs the example's own tests and its browser tests. Run it after a
  change to the example or to anything that it uses.
- `examples/ui_sdk` is a second application, for the guide to UI SDK. `mix test.ui_sdk` tests it, on ports 4770 and 5186,
  and `mix test.all` does not.
- `gizzard_ui` copies its components. After a change to one, run `mix run templates.exs` in `gizzard_ui/`.
- After a change to a marked region, run `mix guides` and `mix test test/gizzard/guides_test.exs`.
