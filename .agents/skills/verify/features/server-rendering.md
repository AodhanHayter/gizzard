# A page is rendered on the server, or left to the browser

`Gizzard.SSR` fills the islands of a finished HTML response with what the Node pool renders. It never makes a page fail: what it cannot render, the browser renders.

## Sub-features

- `ssr-preload` adds a `modulepreload` link for each island's chunk.
- `ssr-fail-island` leaves a throwing island to the browser and renders the others.
- `ssr-fail-page` sends the page as it was when the pool is stopped, broken or over its time budget.
- `ssr-csp` renders under a Content-Security-Policy that allows only scripts with the request's nonce.

## How to get to it (user POV)

The test application chooses the pool and the policy by query parameters, in `test/support/ssr.ex`:

- `/ssr/server-only?fail=throw`: the `#unruly` island throws on the server. `fail=event` reads an event's reply there, `fail=data` reads data that cannot be sent to the browser, and `fail=forget` leaves a rejected promise and renders.
- `/ssr/server-only?pool=stopped`, `?pool=broken`, or `?pool=tight&ms=1000`: no server rendering at all.
- `/ssr?csp=strict`: the policy allows only the nonce. `/ssr?csp=block`: it refuses the inline scripts.

## Driving it

Preconditions: `doctor.sh` exits 0.

- **Preload links.** Run `curl -s http://127.0.0.1:4747/ssr | grep -o 'rel="modulepreload" href="/assets/[A-Za-z]*' | sort`. It lists `Counter`, `Rows` and `Slow` among others.
- **One island fails.** Run `node .agents/skills/verify/scripts/drive.mjs '/ssr/server-only?fail=throw' --name throws --expect '#unruly .count=2' --click '#unruly button' --expect '#unruly button=clicked 1' --expect '#beside .count=2'`. Then `grep -c GZ601 tmp/verify/server.log`, which is at least 1.
- **The pool is stopped.** Run `node .agents/skills/verify/scripts/drive.mjs '/ssr/server-only?pool=stopped' --name stopped --expect '#unruly .count=2' --expect '#beside .count=2'`, and `curl -s 'http://127.0.0.1:4747/ssr/server-only?pool=stopped' | grep -c '_\$HY'`, which is 0.
- **Over the budget.** Run `node .agents/skills/verify/scripts/drive.mjs '/ssr/server-only?pool=tight&ms=1000' --name slow --expect '#unruly .count=2'`. `grep -c GZ602 tmp/verify/server.log` is at least 1.
- **A broken bundle.** `grep -c GZ605 tmp/verify/server.log` is 1, however often `?pool=broken` is loaded.
- **Strict policy.** Run `node .agents/skills/verify/scripts/drive.mjs '/ssr?csp=strict' --name csp --expect '#counter .count=2'`. No console problems.

## Gotchas

- Give `drive.mjs` a URL with `&` in quotes.
- The server logs to `tmp/verify/server.log`. A failure is logged there, not in the page.
- `test/browser/ssr-places.spec.ts` checks which islands the server rendered, by Solid's `_hk` attributes.
