import cloudflare from "@cloudflare/oxlint-config";
import { defineConfig } from "oxlint";

// The preset's React rules assume React semantics (className, hook rules, list keys). Solid's JSX differs.
const reactRulesOff = Object.fromEntries(
  Object.keys(cloudflare.rules ?? {})
    .filter((name) => name.startsWith("react/"))
    .map((name) => [name, "off" as const]),
);

export default defineConfig({
  extends: [cloudflare],
  env: cloudflare.env,
  ignorePatterns: [
    ...cloudflare.ignorePatterns,
    "_build/**",
    "deps/**",
    "priv/static/**",
    "tmp/**",
  ],
  rules: reactRulesOff,
});
