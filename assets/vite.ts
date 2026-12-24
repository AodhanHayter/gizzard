import solid from "@solidjs/vite-plugin";
import type { PluginOption } from "vite";

/** The Vite plugin for an application that renders Gizzard islands. */
export default function gizzard(): PluginOption {
  return [
    solid({ ssr: true }),
    {
      name: "gizzard",
      config: () => ({ resolve: { dedupe: ["solid-js", "@solidjs/web"] } }),
    },
  ];
}
