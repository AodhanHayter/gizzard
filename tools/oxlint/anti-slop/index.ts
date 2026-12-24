import { eslintCompatPlugin } from "@oxlint/plugins";

import { noRuntimeTypeofRule } from "./rules/no-runtime-typeof.ts";
import { noUnknownParametersRule } from "./rules/no-unknown-parameters.ts";

/** The two anti-slop rules that @cloudflare/oxlint-config does not include. */
export default eslintCompatPlugin({
  meta: { name: "anti-slop" },
  rules: {
    "no-runtime-typeof": noRuntimeTypeofRule,
    "no-unknown-parameters": noUnknownParametersRule,
  },
});
