import solid from "@solidjs/vite-plugin";
import tailwindcss from "@tailwindcss/vite";
import gizzard from "gizzard/vite";
import { phoenixVitePlugin } from "phoenix_vite";
import { defineConfig } from "vite";

// The tests move both servers.
const port = Number(process.env.VITE_PORT ?? 5173);

export default defineConfig({
  server: {
    origin: `http://localhost:${port}`,
    port,
    strictPort: true,
    cors: { origin: `http://localhost:${process.env.PORT ?? 4000}` },
  },
  optimizeDeps: { include: ["phoenix", "phoenix_html", "phoenix_live_view"] },
  build: {
    manifest: true,
    rollupOptions: { input: ["js/app.js", "css/app.css"] },
    outDir: "../priv/static",
    emptyOutDir: true,
  },
  plugins: [gizzard(solid), tailwindcss(), phoenixVitePlugin({ pattern: /\.(ex|heex)$/ })],
});
