/** How a message names an island: the way its HEEx call reads. */
export function describeHost(host: HTMLElement): string {
  return `<.${host.dataset.name ?? "solid-island"} id="${host.id}">`;
}

/** Logs one island's failure. Nothing an island does may stop the others, so nothing is thrown. */
export function report(message: string, cause: unknown): void {
  console.error(message, cause);
}
