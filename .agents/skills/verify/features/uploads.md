# Uploads from an island

`createUpload` drives LiveView's own `live_file_input`, which is in the hidden form beside the island. Progress, errors, cancelling and consuming are LiveView's.

## Sub-features

- `upload-pick` adds a file from the file chooser, `upload.add` or a drop.
- `upload-auto` uploads at once and shows progress.
- `upload-errors` shows why an entry or the upload is refused, and cancels entries.
- `upload-consume` consumes the entries on a submit.

## How to get to it (user POV)

- Open `/checkout?source=ecto` (or `ash`). `#photos` takes two `.png` or `.jpg` files of up to 100,000 bytes and uploads them on submit. `#docs` takes three `.txt` files and uploads each at once.
- Each has `.pick` (file chooser), `.add` (adds `added.txt`), entries as `li` with `.percent` and `.errors`, and a Cancel button. Both are drop targets.
- What a submit consumed is in `#server` under `files`.

## Driving it with drive.mjs

Preconditions: `doctor.sh` exits 0.

- **Pick and consume.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name upload-pick --choose '#photos .pick=one.png:10' --expect '#photos li > span=one.png' --click '#submit' --expect '#photos ul='`. `"photos/one.png:10"` is in `#server`.
- **Auto upload.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ash' --name upload-auto --choose '#docs .pick=big.txt:50000' --expect '#docs .percent=100'`.
- **Refused and cancelled.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name upload-errors --choose '#photos .pick=big.png:200000' --expect '#photos li .errors=too_large' --click '#photos li button' --expect '#photos ul='`.
- **Add.** Run `node .agents/skills/verify/scripts/drive.mjs '/checkout?source=ecto' --name upload-add --click '#docs .add' --expect '#docs .percent=100'`.

## Gotchas

- A drop cannot be made with `drive.mjs`; `test/browser/uploads.spec.ts` drops files.
- A submit while a file is uploading waits for it. LiveView reads the form after the upload, so the text controls are read-only meanwhile.
- A submit with a refused entry is not sent at all. That is LiveView's rule.
