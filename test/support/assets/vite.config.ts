import gizzard from "gizzard/vite";
import { defineConfig } from "vite";

export default defineConfig({
  root: import.meta.dirname,
  base: "/assets/",
  publicDir: false,
  plugins: [gizzard()],
  build: {
    outDir: "../../../tmp/test_app/client",
    emptyOutDir: true,
    rolldownOptions: {
      input: "js/app.ts",
      output: { entryFileNames: "app.js", chunkFileNames: "[name]-[hash].js" },
    },
  },
  environments: { ssr: { build: { outDir: "../../../tmp/test_app/server" } } },
});
