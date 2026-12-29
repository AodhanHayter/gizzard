---
name: verify
description: Drive Gizzard's test application, its example application or a freshly installed one in a real browser, and prove that a change to the library works. Gizzard is an Elixir library that embeds SolidJS islands in Phoenix LiveView; its user-facing surface is LiveView pages with islands, plus Mix tasks (installer, doctor, generator). Use after changing anything under lib/, assets/, test/support/ or examples/, before saying a change works, and when a browser test fails and you need to see the page.
---

# Verify Gizzard

Gizzard is a library, so nothing is deployed. What a user of the library touches is a Phoenix LiveView page that renders `<solid-island>` elements, and that is what this skill drives: the test application in `test/support/`, served on `http://127.0.0.1:4747`, in Chromium, Firefox or WebKit. The secondary surface is the Mix tasks (`mix gizzard.list`, `mix gizzard.types`) and the compiler's messages.

The library is in `gizzard/`, and every path of its source here is from there. Run the scripts from the repository root, and `mix` and `npx playwright` in `gizzard/`. Elixir exists only inside the devenv, so `mix` must run as `devenv shell -- mix ...`. The scripts do that themselves. Evidence and logs are in `gizzard/tmp/verify/`, which is written `tmp/verify/` below. Node 24 must be on `PATH`.

This skill proves behaviour by hand for one change. It does not replace the suite: `devenv shell -- mix test.all` runs the Elixir tests, the browser tests in all three browsers, the example application, the docs and the usage rules; `devenv shell -- mix test.install` installs Gizzard into generated applications.

Two other targets have scripts of their own, and are driven with `drive.mjs --base <origin>`: the example application (`scripts/example.sh`, [features/example-application.md](features/example-application.md)) and a freshly installed application (`scripts/app.sh`, [features/installer.md](features/installer.md)), which the doctor and generator recipes use.

## Launch

```sh
.agents/skills/verify/scripts/launch.sh
```

It builds the JavaScript package and the test application's bundles, compiles the Elixir, starts the server, with its pools of Node processes for server rendering, in the background and waits until `GET /basic` answers. It prints `launch: ready at http://127.0.0.1:4747 (pid N)` when the application is usable. A first run takes about a minute. Logs are `tmp/verify/build.log` and `tmp/verify/server.log`.

- The application has no database, no seed data and no sign-in. Each LiveView builds its own state when it mounts, so every page load starts fresh. The `/ash` pages create one record in an in-memory table on each load.
- **The server has no code reloader.** After any change to `lib/`, `assets/` or `test/support/`, run `stop.sh` and `launch.sh` again. `doctor.sh` tells you when this is needed.
- **Only one instance can run.** The port is fixed at 4747. `mix test.all` and `mix test.browser` start their own server on the same port and fail if it is taken, so stop this instance before you run the suite, and never launch while the suite runs. If `launch.sh` says the port is in use, run `doctor.sh`; an instance that is not ours may be the user's, so do not drive it and do not stop it.
- First-time setup that `launch.sh` does not do: the browsers. If a drive fails with "Executable doesn't exist", run `npx playwright install chromium firefox webkit`.

## Doctor

```sh
.agents/skills/verify/scripts/doctor.sh
```

Read-only. Run it first whenever anything looks off, and before a drive if you did not launch in this session. It checks that the server this skill started is alive and owns port 4747, that the page and the browser bundle are served, that `/ssr` is rendered on the server, that it was launched from the current commit, and that no source file changed since launch. Each failed line names the fix. Exit code 0 means the instance is worth driving.

## Drive

```sh
node .agents/skills/verify/scripts/drive.mjs <path> [--base origin] [--name label] [--browser chromium|firefox|webkit] [--allow-problems] [steps...]
```

`drive.mjs` opens the page, waits until the LiveView has joined and every island has the `gz-ready` attribute, runs the steps in order, and takes a snapshot after the load and after every step.

| Step | What it does |
|---|---|
| `--click <css>` | Clicks the element and waits for LiveView's reply, to a click or a submit |
| `--fill <css>=<text>` | Fills an input |
| `--type <css>=<text>` | Types into a control as a user does, 60 ms between keys |
| `--choose <css>=<name>:<bytes>` | Clicks the element and picks one file of that name and size in the file chooser |
| `--value <css>=<text>` | Waits up to 5 s for the control's value to be `<text>`. Fails the run if it never is |
| `--expect <css>=<text>` | Waits up to 5 s for the element's text to equal `<text>`. Fails the run if it never does |
| `--absent <text>` | Fails the run if `<text>` is in the document or in any WebSocket frame received so far |
| `--disconnect`, `--connect` | Calls `liveSocket.disconnect()`, or `connect()` and waits for the join |
| `--back` | The browser's back button |
| `--same-document` | Fails the run if the page was loaded anew since the first load, which proves that a navigation was live |

A worked example, which proves that a server prop update reaches two islands, and that an island removed by the server stops while its sibling keeps updating:

```sh
node .agents/skills/verify/scripts/drive.mjs /toggle --name lifecycle \
  --expect '#stays .count=1' --click '#inc' --expect '#stays .count=2' --expect '#late .count=2' \
  --click '#toggle' --click '#inc' --expect '#stays .count=3'
```

Stable handles in the test application:

- An island's host is `solid-island#<id>`. The id is the island's name (`counter`, `rows`, `probe`, `person_card`) unless the page passes one (`#stays`, `#late`, `#good`, `#stale`, `#fresh`, `#boom-now`, `#boom-later`).
- Every page's server-side buttons have ids named after their event: `#inc`, `#toggle`, `#rename`, `#reverse`.
- Inside a `Counter` island: `h4` is the label, `.count` is the server's count, and the `button` counts local clicks (`clicked N`), which is client-only state.
- The routes are in `test/support/test_app.ex`; the LiveViews are in `test/support/live/`; the Solid components are in `test/support/assets/solid/`; the island declarations are in `test/support/islands.ex`.

The feature map in [`features/`](features/README.md) has one recipe per feature, with the exact commands. Read its index before you drive. A proof that covers one convenient page is incomplete when the map lists other entry points for the feature you changed.

For anything `drive.mjs` cannot express (typing while a form is locked, inspecting DOM node identity, throttling), write a Playwright test in `test/browser/` using `test/browser/fixtures.ts`, and run it with `devenv shell -- npx playwright test <file> --project chromium` **after** `stop.sh`, because Playwright starts its own server.

The Mix tasks are driven directly, in the test environment so that the test application's islands are visible:

```sh
MIX_ENV=test devenv shell -- mix gizzard.list --json
MIX_ENV=test devenv shell -- mix gizzard.types --check
```

## Evidence

Each drive writes `tmp/verify/<time>-<name>/report.json` and one full-page screenshot per snapshot, and prints the same summary. `tmp/` is ignored by git. The report holds, for every snapshot: the step it follows, each island's id, name, readiness, props as the server sent them (the `data-p-*` attributes) and rendered text, and the number and size of WebSocket frames received so far. It also holds every console error, console warning and uncaught error.

What counts as proof:

- Drive the path a user takes: load the page, click the page's own buttons. Do not call the runtime's internals from the page, and do not set attributes by hand to simulate the server.
- Show the action and the resulting state. A snapshot before the click and one after it, with an `--expect` on the value that should change. A final screenshot alone is not proof.
- Check both sides of an island. `props` is what the server sent; `text` and `--expect` are what Solid rendered. A prop that arrived but did not render is a bug, and so is the reverse.
- For "this is not sent", use the frame counts and sizes between two snapshots, or `--absent`. The DOM cannot show what travelled.
- A run with console errors or warnings fails. Pass `--allow-problems` only for a page that fails on purpose (`/isolation`, `/stale`), and then read the `problems` list and confirm each entry is the expected one.
- Prove a browser-sensitive change in all three engines with `--browser`.
- Nothing here is mocked. The server is real Phoenix and Bandit, the client is the real bundle, and the Ash pages use a real in-memory data layer. The `/ssr*` pages go through `Gizzard.SSR` and its Node pool on the production server bundle. The only test code in that path, `test/support/ssr.ex`, chooses the pool and the policy from the query.

For a Mix task, the proof is the command, its output and its exit code.

## Cleanup

```sh
.agents/skills/verify/scripts/stop.sh
```

It stops the one server that `launch.sh` started, after checking that this process still owns port 4747. It never kills by name. It keeps everything else under `tmp/verify/`, so the evidence survives. Run it after a failed attempt too, and always before `mix test.all`.

To discard old evidence, delete its directory under `tmp/verify/` yourself.

## Helpers

| Script | Invocation |
|---|---|
| `scripts/launch.sh` | `.agents/skills/verify/scripts/launch.sh` |
| `scripts/doctor.sh` | `.agents/skills/verify/scripts/doctor.sh` |
| `scripts/drive.mjs` | `node .agents/skills/verify/scripts/drive.mjs <path> [options] [steps...]`; usage is at the top of the file |
| `scripts/stop.sh` | `.agents/skills/verify/scripts/stop.sh` |
| `scripts/example.sh` | `.agents/skills/verify/scripts/example.sh start` or `stop` |
| `scripts/app.sh` | `.agents/skills/verify/scripts/app.sh new [--ssr]`, `start`, `stop` or `dir` |
