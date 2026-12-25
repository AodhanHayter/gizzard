// Stands in for a server bundle in the tests of the Node adapter. Each island's name says what rendering it does.
export async function render(batch, { nonce } = {}) {
  const islands = {};
  for (const { id, name, attributes } of batch) {
    if (name === "loop") {
      let spinning = true;
      while (spinning) {
        spinning = Date.now() > 0;
      }
    }
    if (name === "crash") {
      process.exit(7);
    }
    if (name === "sleep") {
      await new Promise((resolve) => {
        setTimeout(resolve, Number(attributes["data-p-ms"]));
      });
    }
    if (name === "log") {
      console.log("a component logs");
      process.stdout.write("and writes\n");
    }
    islands[id] = { ok: true, html: `<p>${process.pid}</p>` };
  }
  return { script: `<script nonce="${nonce}"></script>`, preload: [], islands };
}
