// The test application again, as a development build, for the diagnostics that only it prints, and as the
// development server that renders and serves the `?dev=vite` pages.
import { defaultClientConditions, defineConfig, mergeConfig } from "vite";

import config, { bundle } from "./vite.config";

export default mergeConfig(
  config,
  defineConfig({
    base: "/assets-dev/",
    mode: "development",
    // The pages come from the test application, so the development server's URLs name their origin.
    server: { origin: "http://localhost:4748" },
    resolve: { conditions: ["development", ...defaultClientConditions] },
    build: { outDir: bundle("client_dev"), minify: false },
    environments: { ssr: { build: { outDir: bundle("server_dev") } } },
  }),
);
