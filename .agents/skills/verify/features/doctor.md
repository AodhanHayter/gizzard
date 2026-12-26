# The doctor says what is wrong with a setup

`mix gizzard.doctor` prints one line per check with a `GZ8xx` code, one fix per failure, and exits 1 when anything
fails. `--format json` prints the same on the last line of standard output.

## Sub-features

- `doctor-healthy` is all `ok` in a fresh install.
- `doctor-broken` names the file, the line and the fix.
- `doctor-skip` skips what it could not run, such as rendering with no Vite server, and does not fail on it.

## Driving it

Preconditions: an application from [installer.md](installer.md), started with `app.sh start` so that Vite renders.

```sh
app=$(.agents/skills/verify/scripts/app.sh dir)
devenv shell -- bash -c 'cd "$1" && mix gizzard.doctor' _ "$app"
```

It ends in `No problems.` and `GZ820` says that `<.hello>` renders through `Gizzard.SSR.Vite`.

**Break it.** With the edit tool, remove the line `await ready` from `$app/assets/js/app.js`, and run it again. It
prints `FAIL  GZ811`, the file and line, the fix, `1 problem.`, and exits 1:

```sh
devenv shell -- bash -c 'cd "$1" && mix gizzard.doctor; echo "exit=$?"; mix gizzard.doctor --format json | tail -1' _ "$app"
```

Put the line back before `liveSocket.connect()`.

In the example application, run it with the same Vite port as `example.sh` uses, or rendering is skipped:
`devenv shell -- bash -c 'cd examples/demo && VITE_PORT=5176 mix gizzard.doctor'`.

## Gotchas

- A line that ends in `(read from <file>)` only read that file. It does not show that the application runs.
- When Mix compiles a dependency first, it prints before the JSON. Read the last line.
- `test/install/doctor_test.exs` breaks each check in turn. Prefer it after a change to the doctor.
