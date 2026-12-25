# Links and navigation from an island

`Link` and `useLive().navigate` and `patch` move between LiveViews, or within one, with no page load. The islands of the new page are rendered by the browser, and the old ones stop.

## Sub-features

- `nav-navigate` goes to another LiveView, and browser back returns.
- `nav-patch` changes the params of the same LiveView, and the island stays.
- `nav-calls` does both from `useLive()`.

## How to get to it (user POV)

- Open `/nav`: a `NavBar` island (`#nav_bar`) with `Link`s and buttons, and a `Counter` `#nav-counter`.
- `/nav/other` has a `Counter` `#other-counter`. `/ssr/nav` is `/nav` rendered on the server.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Navigate and back.** Run `node .agents/skills/verify/scripts/drive.mjs /nav --name nav-navigate --click '#nav_bar .navigate' --expect '#page=other' --expect '#other-counter .count=2' --same-document --back --expect '#page=nav' --expect '#nav_bar .tab=one' --same-document`. In the report, the snapshot after the click lists `other-counter` alone, ready.
- **Patch and back.** Run `node .agents/skills/verify/scripts/drive.mjs /nav --name nav-patch --click '#nav_bar .patch' --expect '#nav_bar .tab=two' --same-document --back --expect '#nav_bar .tab=one' --same-document`.
- **From useLive().** Run `node .agents/skills/verify/scripts/drive.mjs /nav --name nav-calls --click '#nav_bar .patch-call' --expect '#nav_bar .tab=three' --click '#nav_bar .navigate-call' --expect '#other-counter .count=2' --same-document`.
- **Server-rendered.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/nav --name nav-ssr --click '#nav_bar .navigate' --expect '#page=other' --same-document`.

## Gotchas

- That the old page's islands ran their cleanup is not in the DOM. `test/browser/navigation.spec.ts` reads it from `window.cleanups`.
- `Link href` without `navigate` or `patch` is an ordinary link and loads the page, so `--same-document` fails after it.
