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
    "tools/oxlint/anti-slop/**",
    // Third-party files that `mix phx.new` puts in an application.
    "examples/*/assets/vendor/**",
    // The lint reads types, and `mix test.all` does not install UI SDK. `mix test.ui_sdk` type-checks these files.
    "examples/ui_sdk/assets/**",
    // Copies of those files, and what the package's tests and dependencies write.
    "gizzard_ui/tmp/**",
    "gizzard_ui/priv/templates/**",
    "gizzard_ui/deps/**",
    "gizzard_ui/_build/**",
    // Agent tooling, not library source.
    ".agents/**",
  ],
  jsPlugins: [
    ...(cloudflare.jsPlugins ?? []),
    { name: "anti-slop", specifier: "./tools/oxlint/anti-slop/index.ts" },
  ],
  rules: {
    ...reactRulesOff,
    // Untrusted input is decoded once, in a type guard, so `typeof` is allowed only there.
    "anti-slop/no-runtime-typeof": ["error", { allowInTypeGuards: true }],
    "anti-slop/no-unknown-parameters": "error",
  },
});
