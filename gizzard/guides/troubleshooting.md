# Troubleshooting

Start with the doctor. It checks the setup, one line and one fix for each failure:

<!-- code: ../examples/demo/commands.sh#doctor -->
```sh
mix gizzard.doctor
mix gizzard.doctor --format json
```
<!-- /code -->

Every error and warning of Gizzard begins with a code, and the [codes page](../docs/codes.md) lists them all. A code
keeps its meaning across releases.

## The island is empty, or does not react

| Code or symptom | What to do |
|---|---|
| `GZ101`: the component file does not exist | Create it, or name it with `solid :name, from:`. In a Docker build, `assets/` may not be copied yet |
| `GZ403`: the bundle was built from other declarations | Build the assets again, or restart the development server |
| `GZ401`: a chunk did not load | Reload the page. In production, check that the files of the last deploy are still served |
| `GZ404`, `GZ405`: an island did not start, or its component threw | The log line after it is the component's error |
| Nothing happens and there is no error | Check that `app.js` gives the hooks to the `LiveSocket` (`mix gizzard.doctor`) |

## Server rendering

| Code or symptom | What to do |
|---|---|
| Islands are not server-rendered, and no error | Is the adapter configured for this environment, and the plug in the pipeline? |
| `GZ603`: the adapter is not available | In development, is Vite running? In production, does `node` exist on `PATH`, and is the pool big enough? |
| `GZ605`: the server bundle did not start | Build it again with `vite build`. The log has what Node said |
| `GZ601`: an island was not rendered | The component read the browser, or waited for an event. See [server rendering](server-rendering.md) |
| `GZ602`: rendering took too long | Find the slow component, or raise `timeout:` |
| `GZ610`: no nonce | The plug's `nonce:` names an assign that no plug sets |
| `GZ612`: `lazy_html` is missing | Write `{:lazy_html, "~> 0.1"}` in deps, without `only:` |
| `GZ402`: the hydration script did not run | A Content-Security-Policy blocked it. See [deployment](deployment.md) |

## Types and compilation

| Code or symptom | What to do |
|---|---|
| `GZ201`: `gizzard.gen.ts` is stale | `mix gizzard.types`, and commit it |
| The file is not rewritten while the server runs | The endpoint's `reloadable_compilers` must list `:gizzard` |
| `GZ102` to `GZ112`: a declaration is refused | The message says which type or name, and what to write |
| `GZ301`: a value cannot be sent | The message names the prop and the path. Load it, or declare its fields |
| `tsc` cannot find `gizzard` or `solid-js` | Keep `preserveSymlinks` in `tsconfig.json`, and do not set `install-links` in `.npmrc` |

## Installing

| Code or symptom | What to do |
|---|---|
| `GZ702` | The installer added nothing to a file, and printed what to add. Or it printed what to run |
| `GZ703` | The installer stopped, and says what it found. Move your asset build to Vite in `assets/` first, or [set Gizzard up by hand](getting-started.md#set-it-up-by-hand). `mix igniter.install` may have added `gizzard` and `phoenix_vite` before: to undo that, remove the two from `deps` in `mix.exs` and run `mix deps.unlock --unused`, or restore both files from version control, if you had committed them |
| `GZ704` | The message says what your application lacks. If the installer stopped, add it and run the installer again, or undo what was added as for `GZ703` |
| `GZ705` | Make the files and directories that the message names writable, and run the installer again |
| `GZ826` | Before the next build with Vite, move the files that the doctor names to `assets/public/`, or outside `priv/static/` if your application writes them. Leave those that a plugin of Vite writes |
| `GZ701` | Write `gizzard(solid)` in the Vite configuration, with `import solid from "@solidjs/vite-plugin"` |
| `mix test` fails for want of `.vite/manifest.json` | Give the test endpoint a `:vite` watcher, as [testing](testing.md) shows |
