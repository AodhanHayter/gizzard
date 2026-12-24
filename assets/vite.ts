import { resolve } from "node:path";

import solid from "@solidjs/vite-plugin";
import type { PluginOption } from "vite";

/**
 * The Vite plugin for an application that renders Gizzard islands. One `vite build` writes two bundles:
 *
 * - the browser bundle, from the application's own entry, with one chunk per island and a manifest;
 * - the server bundle, `server.mjs`, with its dependencies inside it, from the registry at
 *   `solid/gizzard.gen.ts` under the Vite root. It goes to `../priv/ssr`.
 *
 * Vite's `environments.ssr.build` overrides where the server bundle comes from and goes to.
 */
export default function gizzard(): PluginOption {
  return [
    solid({ ssr: true }),
    {
      name: "gizzard",
      config(config) {
        // What a plugin returns overrides the application's config, so only what it left unset is filled in.
        const server = config.environments?.["ssr"]?.build;

        return {
          // Makes `vite build` build every environment, not only the browser's.
          builder: {},
          resolve: { dedupe: ["solid-js", "@solidjs/web"] },
          environments: {
            client: { build: { manifest: true } },
            ssr: {
              resolve: { noExternal: true },
              build: {
                outDir: server?.outDir ?? "../priv/ssr",
                rolldownOptions: {
                  input:
                    server?.rolldownOptions?.input ??
                    resolve(config.root ?? ".", "solid/gizzard.gen.ts"),
                  output: { entryFileNames: "server.mjs", codeSplitting: false },
                },
              },
            },
          },
        };
      },
    },
  ];
}
