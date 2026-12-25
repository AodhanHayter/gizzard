# HEEx slots inside an island

A `slot` is HEEx that LiveView renders and keeps patching inside an island. The component places each slot as one element.

## Sub-features

- `slot-patch` updates a slot's content in the same DOM nodes.
- `slot-live` runs `phx-click`, `phx-hook`, forms, LiveComponents and nested islands inside a slot.
- `slot-move` keeps the nodes while the component hides, shows or moves the slot's place.
- `slot-gone` follows a slot that the server takes away and gives again.
- `slot-twice` logs `GZ416` for a slot placed twice.
- `slot-ssr` hydrates server-rendered slot content.

## How to get to it (user POV)

- Open `/slots`: two `Card` islands, `#card` and `#other`. The default slot of `#card` holds `#body`, its header `#head`, and its footer `#text`, `#click`, `#hooked`, `#input`, a `Counter` island `#nested`, a `Panel` island `#slotted` and a LiveComponent `#component`. The footer of `#other` holds a form.
- `#set-text`, `#take-footer` and `#give-footer` change what the server renders. Each card has buttons `.show`, `.rotate` and `.twice`.
- A `Panel` island `#ported` stands in a `<.portal>` of the page's own.
- Open `/ssr/slots` for the server-rendered page.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Patch and events.** Run `node .agents/skills/verify/scripts/drive.mjs /slots --name slot-patch --expect '#card .children #body=body 0' --expect '#card article #text=footer 0' --click '#set-text' --expect '#card .children #body=body 1' --expect '#card article #text=changed' --expect '#card #hooked=hook 1' --click '#card #click' --expect '#card #click=clicked 1' --click '#card #component-click' --expect '#card #component-click=component 1' --click '#card #slotted .more' --expect '#slotted .said=replied 2' --fill '#slot-q=tea' --click '#slot-send' --expect '#other article #other-text=changed'`.
- **Hide, show, move.** Run `node .agents/skills/verify/scripts/drive.mjs /slots --name slot-move --click '#card #nested button' --click '#card > [data-root] .show' --click '#set-text' --click '#card > [data-root] .show' --expect '#card article #text=changed' --expect '#card #nested button=clicked 1' --click '#card > [data-root] .rotate' --expect '#card .footer > :last-child=' --expect '#card article #text=changed'`.
- **Taken and given.** Run `node .agents/skills/verify/scripts/drive.mjs /slots --name slot-gone --click '#take-footer' --expect '#card article=' --click '#give-footer' --expect '#card article #text=footer 0' --click '#card #click' --expect '#card #click=clicked 1'`.
- **Placed twice.** Run `node .agents/skills/verify/scripts/drive.mjs /slots --name slot-twice --allow-problems --click '#card > [data-root] .twice' --expect '#card aside #text=footer 0'`. `problems` holds one `GZ416`.
- **Server-rendered.** Run `node .agents/skills/verify/scripts/drive.mjs /ssr/slots --name slot-ssr --expect '#card article #text=footer 0' --click '#set-text' --expect '#card article #text=changed' --click '#card #click' --expect '#card #click=clicked 1'`.

## Gotchas

- `drive.mjs` shows that the text is right, not that the nodes are the same ones. Node identity, focus and the hook's single mount are proven by `test/browser/slots.spec.ts`, and hydration by `test/browser/server-rendered.spec.ts`.
- A slot's input that does not have the focus is reset by the next patch, as any LiveView input is.
- A locked form does not hold a slot back, only the props.
