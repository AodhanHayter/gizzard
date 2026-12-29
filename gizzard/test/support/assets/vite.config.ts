import { join } from "node:path";
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
import { defineConfig } from "vite";

// `GIZZARD_LIVE_VIEW=main` and `GIZZARD_DEPS=oldest` bundle the clients of the versions that mix.exs fetches for them,
// and have an output directory of their own.
function ownDirectory(): string {
  if (process.env["GIZZARD_LIVE_VIEW"] === "main") {
    return "live_view_main";
  }
  return process.env["GIZZARD_DEPS"] === "oldest" ? "oldest" : "";
}

const own = ownDirectory();
const tmp = join(import.meta.dirname, "../../../tmp", own);
const client = (name: string): string => join(tmp, "deps", name);

/** Where the bundle `name` of the test application goes. */
export const bundle = (name: string): string => join(tmp, "test_app", name);

export default defineConfig({
  root: import.meta.dirname,
  base: "/assets/",
  publicDir: false,
  plugins: [gizzard(solid)],
  resolve: {
    alias:
      own === ""
        ? {}
        : { phoenix: client("phoenix"), phoenix_live_view: client("phoenix_live_view") },
  },
  build: {
    outDir: bundle("client"),
    emptyOutDir: true,
    rolldownOptions: {
      input: "js/app.ts",
      output: { entryFileNames: "app.js", chunkFileNames: "[name]-[hash].js" },
    },
  },
  environments: { ssr: { build: { outDir: bundle("server") } } },
});
