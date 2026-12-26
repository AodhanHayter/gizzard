import { defineConfig } from "vite";
import { phoenixVitePlugin } from "phoenix_vite";
import tailwindcss from "@tailwindcss/vite";
// region: vite_imports
import solid from "@solidjs/vite-plugin";
import gizzard from "gizzard/vite";
// endregion

// The tests move both servers.
const port = Number(process.env.VITE_PORT ?? 5173);

export default defineConfig({
  server: {
    origin: `http://localhost:${port}`,
    port,
    strictPort: true,
    cors: { origin: `http://localhost:${process.env.PORT ?? 4000}` },
  },
  optimizeDeps: {
    // https://vitejs.dev/guide/dep-pre-bundling#monorepos-and-linked-dependencies
    include: ["phoenix", "phoenix_html", "phoenix_live_view"],
  },
  build: {
    manifest: true,
    rollupOptions: {
      input: ["js/app.js", "css/app.css"],
    },
    outDir: "../priv/static",
    emptyOutDir: true,
  },
  // LV Colocated JS and Hooks
  // https://hexdocs.pm/phoenix_live_view/Phoenix.LiveView.ColocatedJS.html#module-internals
  resolve: {
    alias: {
      "@": ".",
      "phoenix-colocated": `${process.env.MIX_BUILD_PATH}/phoenix-colocated`,
    },
  },
  plugins: [
    // region: vite_plugin
    gizzard(solid),
    // endregion
    tailwindcss(),
    phoenixVitePlugin({
      pattern: /\.(ex|heex)$/,
    }),
  ],
});
