import { join } from "node:path";
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
import { defineConfig } from "vite";

// `GIZZARD_LIVE_VIEW=main` bundles the client of LiveView's `main` branch, which mix.exs fetches, and has an output
// directory of its own.
const main = process.env["GIZZARD_LIVE_VIEW"] === "main";
const tmp = join(import.meta.dirname, "../../../tmp", main ? "live_view_main" : "");

/** Where the bundle `name` of the test application goes. */
export const bundle = (name: string): string => join(tmp, "test_app", name);

export default defineConfig({
  root: import.meta.dirname,
  base: "/assets/",
  publicDir: false,
  plugins: [gizzard(solid)],
  resolve: {
    alias: main ? { phoenix_live_view: join(tmp, "deps/phoenix_live_view") } : {},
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
