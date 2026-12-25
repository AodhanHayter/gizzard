// `createUpload`: an `:upload` prop as entries, errors and the ways to add files. The file input is LiveView's
// own `live_file_input`, in the form beside the island, and everything that happens to a file is LiveView's.
import { uploadFiles } from "./client-events.js";
import { useLive } from "./context.js";
import type { Upload, UploadEntry } from "./types.js";

export interface UploadControls {
  /** The files that were chosen, with their progress and errors. Reactive. */
  readonly entries: () => ReadonlyArray<UploadEntry>;
  /** The errors of the upload as a whole, such as `"too_many_files"`. Reactive. */
  readonly errors: () => ReadonlyArray<string>;
  /** Opens the file picker. Call it from a click or a key press, or the browser ignores it. */
  readonly pick: () => void;
  /** Adds files, such as those of a paste. */
  readonly add: (files: FileList | ReadonlyArray<File>) => void;
  /** Spread it on the element that takes dropped files. */
  readonly dropTarget: () => { readonly "phx-drop-target": string };
}

/**
 * The controls of an upload prop:
 *
 *     const photos = createUpload(() => props.photos);
 *     <div {...photos.dropTarget()}><button type="button" onClick={photos.pick}>Choose</button></div>
 *
 * To cancel an entry, declare an event whose handler calls `cancel_upload/3`.
 */
export function createUpload(upload: () => Upload): UploadControls {
  const live = useLive();
  return {
    entries: () => upload().entries,
    errors: () => upload().errors,
    pick: () => {
      document.getElementById(upload().ref)?.click();
    },
    add: (files) => {
      void uploadFiles(live.el, upload().name, Array.from(files));
    },
    // A new LiveView has a new ref, which an attribute in JSX would not follow on an ignored element.
    dropTarget: () => ({ "phx-drop-target": upload().ref }),
  };
}
