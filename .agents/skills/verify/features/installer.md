# The installer sets up a fresh Phoenix application

`mix igniter.install gizzard` moves a `mix phx.new` application to Vite, adds Gizzard and one island at `/gizzard`,
and with `--ssr` renders it on the server. Running it again changes nothing.

## Sub-features

- `install-fresh` sets up a new application with no prompts.
- `install-ssr` adds the plug, the adapters and `lazy_html` in every environment.
- `install-again` changes no file.
- `install-custom` leaves a file whose anchor is missing and prints the lines to add (`GZ702`).

## How to get to it (user POV)

`mix igniter.install gizzard [--ssr]`. The script makes the application under the system's temporary directory, with
Gizzard's package in `deps/`, as a Hex dependency is. It needs the network.

## Driving it

Preconditions: none. Ports 4000 and 5173 are free.

1. `.agents/skills/verify/scripts/app.sh new --ssr` (a few minutes). Its output goes to `tmp/verify/app.log`, which
   must hold no `GZ70` warning.
2. `.agents/skills/verify/scripts/app.sh start`, then
   `node .agents/skills/verify/scripts/drive.mjs /gizzard --base http://localhost:4000 --name installed --expect '#hello p=Hello, Gizzard!' --click '#hello button' --expect '#hello button=Clicked 1 times'`.
3. **Again.** Take a digest of the files, install again, and take it again. The two must be the same:

   ```sh
   app=$(.agents/skills/verify/scripts/app.sh dir)
   (cd "$app" && find lib config assets/js assets/css assets/solid assets/package.json assets/tsconfig.json mix.exs mix.lock -type f | sort | xargs shasum | shasum)
   devenv shell -- bash -c 'export MIX_ARCHIVES=$PWD/tmp/mix_archives; cd "$1" && mix igniter.install gizzard@path:deps/gizzard --yes --ssr' _ "$app"
   (cd "$app" && find lib config assets/js assets/css assets/solid assets/package.json assets/tsconfig.json mix.exs mix.lock -type f | sort | xargs shasum | shasum)
   ```

4. `.agents/skills/verify/scripts/app.sh stop`.

## Gotchas

- The application must be outside this repository: inside it, Node resolves a missing package from the
  repository's `node_modules`, and a broken install passes.
- `mix test.install` runs the same checks and more (`test/install/`): a customised `app.js`, a release, the built
  package. Prefer it before a commit that touches the installer.
- The `igniter_new` archive removes Igniter after it installs, so `mix gizzard.install` alone says `GZ703`. Run the
  `igniter.install` command again instead.
