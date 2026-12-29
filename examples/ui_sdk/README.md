# UI SDK in Gizzard islands

[UI SDK](https://ui-sdk.dev)'s Select, Combobox and Dialog in Phoenix LiveView, written in Solid and called from HEEx.
The guide [UI SDK components](../../gizzard/guides/ui-sdk.md) explains the code and takes it from here.

Gizzard itself does not depend on UI SDK. This application is apart from `examples/demo` because UI SDK is in beta: it
has its own lock files, and `mix test.ui_sdk` in `gizzard/` tests it.

To run it, build Gizzard: `mix deps.get` in `gizzard/`, then `npm ci` and `npm run build` in the root of the
repository. Then run these here. Ports 4000 and 5173 must be free:

    mix setup
    mix phx.server
