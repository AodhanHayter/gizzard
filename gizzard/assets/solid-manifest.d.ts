// The module that `@solidjs/vite-plugin` provides: the client build's manifest, and in development a resolver
// over Vite's module graph. Solid's `lazy` cannot render on the server without it.
declare module "virtual:solid-manifest" {
  import type { AssetManifest, AssetResolver } from "@solidjs/web";

  const manifest: AssetManifest | AssetResolver;
  export default manifest;
}
