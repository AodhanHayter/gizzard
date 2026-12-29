# Diagnostic codes

Every Gizzard error and warning starts with a code. A code keeps its meaning across releases.

| Code | Where | What happened |
|---|---|---|
| `GZ101` | compile, warning | An island's component file does not exist. In a Docker build, `assets/` may not be copied yet |
| `GZ102` | compile | A declared type is not a type, or not one that can cross to the browser, or `key:` is not an atom. A payload or a reply holds a form, stream, upload or JS command, or a prop holds a JS command or a stream inside a value. A stream's rows are not objects, or hold a form, stream, upload or JS command |
| `GZ103` | compile | A struct type names no fields. Only an Ash resource may be used bare |
| `GZ104` | compile | A field list names a field that does not exist, is not public, or has no fields of its own; or a resource holds itself |
| `GZ105` | compile | A prop, slot or event name has capitals or other characters that attribute names cannot keep, a prop is `id`, `class` or `ssr`, a push name is not an atom, or a prop or slot is named `children` beside the slot `:inner_block` |
| `GZ106` | compile | A slot of an island declares attributes, which an island's slot cannot take |
| `GZ108` | compile | `values:` on a type that is not `:string`, `:boolean`, `:integer`, `:float` or `:atom` |
| `GZ109` | compile | An island is declared twice, or its function already exists, or one island declares an event or a push twice |
| `GZ110` | compile | `solid` was given an option other than `from:` and `ssr:`, or `event` one other than `reply:` and `required:` |
| `GZ111` | compile | The payload of an event or a push, or a reply, is not a shape |
| `GZ112` | compile | A form or upload prop is not `required: true`, an island has two forms, a field of a form's shape has a type that no control holds, or a form, `:upload` or `{:write_only, type}` is inside another value |
| `GZ201` | `mix compile`, `mix gizzard.types --check` | `gizzard.gen.ts` is stale or does not exist, or an island under `test/` has no `assets/solid/` of its own there |
| `GZ202` | `mix compile`, `mix gizzard.types` | Two islands have one name |
| `GZ301` | render, `push_<island>`, `reply_<island>` | A value cannot be sent as its declared type, a payload or a stream row has a key or a struct that its shape does not declare, or a stream prop was given something other than a stream (`Gizzard.EncodeError`) |
| `GZ401` | browser | An island's chunk did not load, or took over 5 seconds |
| `GZ402` | browser | The server rendered islands but the hydration script did not run |
| `GZ403` | browser, server render | The server's declarations differ from the ones the browser bundle was built from. The island does not start, or stops updating |
| `GZ404` | browser | An island did not load or did not start |
| `GZ405` | browser, server render | An island's component, a push handler or a JS command threw. On the server: a promise that nobody catches, or a throw in a timer, which Node prints to its stderr. No page is affected |
| `GZ406` | browser, server render | A prop attribute or a stream row is not JSON |
| `GZ407` | browser, development | Rows of a list have no key field |
| `GZ408` | browser | The islands could not start |
| `GZ409` | server render | Something that only one of the two builds has was used in the other, such as an event or a push while the server renders |
| `GZ410` | browser | An event was pushed from an island that is not inside a LiveView, such as one in the root layout or a controller's page |
| `GZ411` | browser | An event got no reply: the connection was lost, the LiveView crashed, the push timed out or the LiveView did not join |
| `GZ412` | browser | A target matched no element or more than one, so there is no single reply |
| `GZ413` | browser | An event was not pushed: its island was removed, or the call did not pass `on_<name>` |
| `GZ414` | browser | `useLive().js()` was called before LiveView mounted the island |
| `GZ415` | browser | `Link` was given a URL that LiveView's `<.link>` refuses, such as a `javascript:` one, or a `mailto:` one for `navigate` or `patch`. The link is shown without a destination |
| `GZ416` | browser | A component placed one slot in two places. Only one of them shows it |
| `GZ417` | browser | An island with a slot, a stream, a form or an upload is a direct child of a native stream container. Put one element around it |
| `GZ418` | browser, server render | A component asked `createForm` for a field or a list that the form's shape does not declare |
| `GZ419` | browser | A component called `set()` of a field of `createForm`, or of `createControl`, without the `<select>` that takes `hidden()` |
| `GZ501` | test | `Gizzard.Test.island/2` found no such island |
| `GZ502` | test | `Gizzard.Test.island/2` found more than one |
| `GZ503` | `Gizzard.Info.islands/1` | The application could not be loaded |
| `GZ504` | test | `emit/3`, `assert_push/3` or `slot_html/2` was given an event, push or slot that the island does not declare or does not wire, or an island that was not read from a live view |
| `GZ505` | test | The payload given to `emit/3`, or a key in the pattern of `assert_push/3`, does not match the declaration |
| `GZ506` | test | `Gizzard.Test.island/2` was given an element that holds the island but not the slot or the stream that is rendered beside it |
| `GZ601` | server render | An island could not be rendered on the server, so the browser renders it. The log has the error and its source position. The text of an error that a component throws is the component's own, with any data that it put there |
| `GZ602` | server render | The islands of a page took longer than the adapter's time budget, so the page was sent as it was |
| `GZ603` | server render | The adapter is not available, or each of its processes is busy, so pages are sent without server rendering. Logged at most once a minute |
| `GZ604` | server render | The adapter's answer is not one for the islands that it was asked for |
| `GZ605` | server render | The server bundle did not start in Node, or there is no `node`. Logged once, until it starts |
| `GZ606` | server render | An island's DOM id cannot be a render id, so the browser renders that island |
| `GZ607` | router, server render, application start | `plug Gizzard.SSR` got an option that it does not take, `config :gizzard, :ssr` is not a module or `{module, options}`, or `Gizzard.SSR.Node` got no `bundle:` |
| `GZ609` | server render | The plug failed. The page was sent as it was |
| `GZ610` | server render | The conn assign that `nonce:` names holds no nonce. Logged at most once a minute |
| `GZ611` | application start | The adapter did not start, for example because of its options. Pages are sent without server rendering, and Gizzard tries again after a growing pause. Logged once, until it starts |
| `GZ612` | router | `plug Gizzard.SSR` needs the `lazy_html` package, and the environment does not have it. `mix phx.new` asks for it in tests only |
| `GZ701` | Vite configuration | `gizzard()` got no Solid plugin. Pass the default export of `@solidjs/vite-plugin`: `gizzard(solid)` |
| `GZ702` | `mix gizzard.install`, warning | Gizzard added nothing to a file, or did not install the npm packages. The message gives the lines to add and where, or what to run |
| `GZ703` | `mix gizzard.install` | The installer stopped and changed no file: Igniter or `phoenix_vite` is missing, the application builds its assets its own way, and not with Vite in `assets/`, `config/dev.exs` sets `static_url`, or it cannot move all your files out of `priv/static/` and `priv/ssr/`. The message says what it found. See [below](#when-the-installer-stops) |
| `GZ704` | `mix gizzard.install` | The application does not have what an Elixir change needs. Without a router, an endpoint, a LiveView socket or an entry file, in an umbrella without the link that [its steps](../guides/getting-started.md#umbrellas) make, or where a file of yours has the place of one that it writes, the installer stops and changes no file: see [below](#when-the-installer-stops). Without a `:browser` pipeline or `html_helpers/0` it goes on, and prints the lines to add |
| `GZ705` | `mix gizzard.install` | The installer stopped and changed no file: a file or a directory that it has to change is read-only, or a link leads nowhere. The message names each. See [below](#when-the-installer-stops) |
| `GZ801` | `mix gizzard.doctor` | Elixir is older than 1.20 |
| `GZ802` | `mix gizzard.doctor` | LiveView is missing or older than 1.2.18 |
| `GZ803` | `mix gizzard.doctor` | The LiveView JavaScript client is not the server's version |
| `GZ804` | `mix gizzard.doctor` | There is no Node 24 or later on `PATH` |
| `GZ805` | `mix gizzard.doctor` | The npm package `gizzard` is missing, of another version, or a copy instead of a link |
| `GZ806` | `mix gizzard.doctor` | `solid-js` or `@solidjs/web` is missing, older than 2.0.0, or installed twice |
| `GZ807` | `mix gizzard.doctor` | The Vite configuration does not have `gizzard(solid)`, or calls `gizzard()` without its argument |
| `GZ808` | `mix gizzard.doctor` | `tsconfig.json` does not have Solid's `jsxImportSource` |
| `GZ809` | `mix gizzard.doctor` | The entry file does not import the island hooks |
| `GZ810` | `mix gizzard.doctor` | The entry file does not give the hooks to the `LiveSocket` |
| `GZ811` | `mix gizzard.doctor` | The entry file connects before islands hydrate |
| `GZ812` | `mix gizzard.doctor` | `compilers:` lacks `:gizzard`, or lost `:phoenix_live_view` in an application with colocated code |
| `GZ813` | `mix gizzard.doctor` | An endpoint that reloads code lacks `:gizzard` in `reloadable_compilers` |
| `GZ814` | `mix gizzard.doctor` | `mix phx.digest` renames Vite's files, or a layout loads a file that Vite does not write |
| `GZ817` | `mix gizzard.doctor` | Server rendering is set up in part: the plug without an adapter in production, or an adapter without the plug. `ok` also says that it is off |
| `GZ818` | `mix gizzard.doctor` | `lazy_html` is not a dependency in every environment, with server rendering on |
| `GZ819` | `mix gizzard.doctor` | The plug has a nonce and no root layout has the `csp-nonce` meta tag |
| `GZ820` | `mix gizzard.doctor` | An island does not render through the adapter, the adapter does not start, or the server bundle is not built. `skip` when it could not be run, or when the sample values may be the reason |
| `GZ821` | `mix gizzard.doctor` | The Dockerfile runs `mix assets.setup` before it copies `assets` |
| `GZ822` | `mix gizzard.doctor` | The Dockerfile has no Node in a stage that builds the assets, or in the last one, which renders on the server |
| `GZ823` | `mix gizzard.doctor` | The application does not compile, so only its files were checked |
| `GZ824` | `mix gizzard.doctor` | `--format` is neither `text` nor `json` |
| `GZ825` | `mix gizzard.doctor` | `config/runtime.exs` raised, so what it sets was not checked. `skip` where it may only lack an environment variable of another machine |
| `GZ826` | `mix gizzard.doctor` | The next build with Vite empties `priv/static/` and deletes files there that are not in `assets/public/`. `skip` where there was a build, since a plugin of Vite may have written them and may write them again |
| `GZ827` | `mix gizzard.doctor` | The endpoint starts esbuild or Tailwind and not Vite, whose files the root layout loads. `skip` where that cannot be told from the layout and the watchers, such as with Tailwind alone |
| `GZ828` | `mix gizzard.doctor` | It ran in the root of an umbrella, and it checks one application |
| `GZ901` | `mix gizzard.gen.island` | A name or a `name:type` argument is not one that it takes |
| `GZ902` | `mix gizzard.gen.island` | The name is taken, by an island, a function or a component file. Nothing was written |
| `GZ903` | `mix gizzard.gen.island` | There is no islands module to write to, or more than one: name it with `--module` |
| `GZ904` | `mix gizzard.gen.island` | The declaration and the component were written, and `mix gizzard.types` failed after that. Its output is above the message |

## When the installer stops

`mix gizzard.install` and `mix igniter.install gizzard` then exit with status 1, and the installer has changed no file.
`mix igniter.install` may have added `gizzard` and `phoenix_vite` to `mix.exs` and `mix.lock` before. To undo that,
remove the two from `deps` in `mix.exs` and run `mix deps.unlock --unused`. Or restore both files from version control,
if you had committed them.

If another package stops `mix igniter.install`, or one that runs Gizzard's installer inside its own, that command exits
with status 0 although nothing was installed. So a script should run `mix gizzard.doctor` after it, which then exits
with 1.
