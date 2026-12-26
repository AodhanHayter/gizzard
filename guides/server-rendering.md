# Server rendering

With server rendering, a page shows its islands before any JavaScript runs, and the browser adopts that HTML
instead of building it again. `Gizzard.SSR` is a plug that fills the islands of the finished response, so no
component and no call site changes. `mix igniter.install gizzard --ssr` sets it up, and it can be added to an
application later by the same command.

The plug goes into the pipeline of your pages, and does nothing until `config :gizzard, :ssr` names an adapter.

**In development**, the Vite development server renders, with your components as they are now:

<!-- code: examples/demo/config/dev.exs#dev_ssr -->
```elixir
config :gizzard, ssr: {Gizzard.SSR.Vite, url: "http://localhost:#{vite_port}"}
```
<!-- /code -->

When pages come from Phoenix and modules from Vite on a port of its own, Vite must know its origin
(`server.origin`), or an island with a `lazy()` part renders again in the browser. The development server answers
only requests from its own machine.

**In a release**, a pool of Node processes runs the server bundle:

<!-- code: examples/demo/config/prod.exs#prod_ssr -->
```elixir
config :gizzard, ssr: {Gizzard.SSR.Node, bundle: {:demo, "priv/ssr/server.mjs"}}
```
<!-- /code -->

`vite build` writes `priv/ssr/server.mjs` beside the browser bundle. **The machine or image that runs the release
needs Node 24 or later on `PATH`**, and no `node_modules`. `Gizzard.SSR.Node` has options for the size of the pool
and the time budget of a page, which is 1 second. A page waits at most half of it for a free process; when all are
busy for longer, it is sent without server rendering and the log says `GZ603`: raise `pool_size:`.

## What is rendered on the server

The islands of the first response, in a LiveView, a nested LiveView, the root and app layouts and a controller's
page, with their props, the rows of their streams, the content of their slots, and the islands in those slots. What
a component reads under `<Loading>`, and its `lazy()` parts, are in the HTML.

Rendered in the browser instead:

- islands that appear later, after live navigation or a patch;
- an island with `ssr={false}` on its call, or declared `solid :name, ssr: false`;
- an island in `<noscript>`, in a `<template>` or in a `<.portal>` of your own;
- an island whose DOM id holds anything but letters, digits, `-`, `_`, `:` and `.`;
- every island of a response that is chunked, sent with `send_file` or already compressed.

## Write a component that renders without a browser

- **Do not read `window` or `document`** while it renders, or at the top of its module.
- **Do not wait for an event's reply while it renders.** There is no LiveView yet, so `props.on_<name>()` rejects
  and the browser renders the island. Pass what the first render needs as a prop.
- **Return plain data from an async memo.** Solid sends it to the browser, and cannot send a function, a class
  instance, a symbol or a module.
- **Keep state in the component.** A module's own variables are shared by every request that one Node process
  serves.
- Solid's `createUniqueId()` gives ids such as `cart~0000001`. In a CSS selector `~` has a meaning, so write
  `querySelector("#" + CSS.escape(id))`.

**Strip `<solid-island>` from HTML that a user supplies**: the plug renders every island that it finds.

## Failures

A page never fails because of server rendering, and neither does your application. A component that throws is
rendered in the browser and the others stay server-rendered. When the adapter is down, busy or over its time budget,
the page is sent as it was. Each failure is logged with a [code](../docs/codes.md), and the `[:gizzard, :ssr]`
telemetry span reports it. **The log holds the error of a component as the component wrote it**: `throw new
Error("no price for " + props.email)` puts the address in your log. Gizzard's own messages hold no props.

For a Content-Security-Policy and for the Dockerfile, see [deployment](deployment.md).
