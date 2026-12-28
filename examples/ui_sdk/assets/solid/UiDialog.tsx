// region: ui_dialog
import {
  Dialog,
  DialogBackdrop,
  DialogClose,
  DialogContent,
  DialogTitle,
} from "@ui-sdk/solid/dialog";
import { createSignal } from "solid-js";

import type { UiDialogProps } from "./gizzard.gen";

export default function UiDialog(props: UiDialogProps) {
  // The server opens it. It closes at once, and the server hears of it.
  const [open, setOpen] = createSignal(() => props.open);
  const change = (next: boolean) => {
    setOpen(next);
    if (!next) {
      void props.on_close({});
    }
  };
  return (
    <Dialog open={open()} onOpenChange={change}>
      <DialogBackdrop />
      <DialogContent>
        <DialogTitle>{props.title}</DialogTitle>
        {props.children}
        <DialogClose>Cancel</DialogClose>
      </DialogContent>
    </Dialog>
  );
}
// endregion
