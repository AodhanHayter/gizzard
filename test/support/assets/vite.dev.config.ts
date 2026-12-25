// The test application again, as a development build, for the diagnostics that only it prints.
import { defaultClientConditions, defineConfig, mergeConfig } from "vite";

import config from "./vite.config";

export default mergeConfig(
  config,
  defineConfig({
    base: "/assets-dev/",
    mode: "development",
    resolve: { conditions: ["development", ...defaultClientConditions] },
    build: { outDir: "../../../tmp/test_app/client_dev", minify: false },
    environments: { ssr: { build: { outDir: "../../../tmp/test_app/server_dev" } } },
  }),
);
