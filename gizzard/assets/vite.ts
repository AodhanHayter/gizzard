import type { IncomingMessage, ServerResponse } from "node:http";
import { resolve } from "node:path";

// Types only. A package that Mix holds in `deps/` can import neither `vite` nor the Solid plugin: npm links it, so
// Node looks for them from that directory and finds none. The application's configuration hands the plugin in.
import type solidPlugin from "@solidjs/vite-plugin";
import type {
  DevEnvironment,
  PluginOption,
  Rolldown,
  RunnableDevEnvironment,
  ViteDevServer,
} from "vite";

import { surviveIslands, within } from "./left-behind.js";
import type { Islands, RenderInput } from "./registry.js";

// The one thing that the development server renders for Gizzard.
const ENDPOINT = "/__gizzard/render";
const MAX_BODY = 20_000_000;

interface Request {
  islands: ReadonlyArray<RenderInput>;
  nonce: string | null;
}

interface ServerEntry {
  render: Islands["render"];
}

function isRequest(value: unknown): value is Request {
  return (
    typeof value === "object" &&
    value !== null &&
    "islands" in value &&
    Array.isArray(value.islands) &&
    "nonce" in value
  );
}

const isPath = (input: unknown): input is string => typeof input === "string";

function isServerEntry(value: unknown): value is ServerEntry {
  return (
    typeof value === "object" &&
    value !== null &&
    "render" in value &&
    typeof value.render === "function"
  );
}

// Why a request is not one that the application on this machine sent, if it is not. A page in a browser sends an
// `origin` with every POST, and reaches a server under another host name only with that name in `host`.
function refusal({ method, headers, socket }: IncomingMessage): [number, string] | undefined {
  if (method !== "POST") {
    return [405, "only POST is answered"];
  }
  const local = /^(127\.0\.0\.1|::1|::ffff:127\.0\.0\.1)$/u.test(socket.remoteAddress ?? "");
  if (!local || !/^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/u.test(headers.host ?? "")) {
    return [403, "only this machine is answered, at localhost"];
  }
  if (headers.origin !== undefined) {
    return [403, "a page in a browser is not answered"];
  }
  if (headers["content-type"] !== "application/json") {
    return [415, "only application/json is read"];
  }
  return undefined;
}

async function body(request: IncomingMessage): Promise<string> {
  let text = "";
  request.setEncoding("utf8");
  for await (const chunk of request) {
    text += String(chunk);
    if (text.length > MAX_BODY) {
      throw new Error("the request is too large");
    }
  }
  return text;
}

const isRunnable = (environment: DevEnvironment): environment is RunnableDevEnvironment =>
  "runner" in environment;

async function render(server: ViteDevServer, entry: string, text: string): Promise<string> {
  if (entry === "") {
    throw new Error(
      "environments.ssr.build.rolldownOptions.input must be the path of one registry",
    );
  }
  const request: unknown = JSON.parse(text);
  if (!isRequest(request)) {
    throw new Error("the request is not a render request");
  }
  const environment = server.environments["ssr"];
  if (environment === undefined || !isRunnable(environment)) {
    throw new Error("Vite's ssr environment cannot run modules");
  }
  // Loaded anew after a change, as any module of the application is.
  const module: unknown = await environment.runner.import(entry);
  if (!isServerEntry(module)) {
    throw new Error(`${entry} exports no render function`);
  }
  const result = await module.render(request.islands, {
    nonce: request.nonce ?? undefined,
    assetOrigin: server.config.server.origin,
    within,
  });
  return JSON.stringify({ ok: result });
}

// Once in the process, although Vite makes a new server when its configuration changes.
let surviving = false;

function survive(): void {
  if (!surviving) {
    surviving = true;
    surviveIslands((cause) => {
      // Not an island's, so the process ends, as it does without Gizzard.
      throw cause;
    });
  }
}

async function answer(
  server: ViteDevServer,
  entry: string,
  request: IncomingMessage,
  response: ServerResponse,
): Promise<void> {
  const send = (status: number, type: string, text: string): void => {
    response.writeHead(status, { "content-type": type, "cache-control": "no-store" });
    response.end(text);
  };
  const refused = refusal(request);
  if (refused !== undefined) {
    send(refused[0], "text/plain", refused[1]);
    return;
  }
  try {
    send(200, "application/json", await render(server, entry, await body(request)));
  } catch (error) {
    const failure = error instanceof Error ? (error.stack ?? error.message) : String(error);
    send(500, "text/plain", failure);
  }
}

const missingSolid =
  'gizzard GZ701: gizzard() in the Vite configuration got no Solid plugin. Expected gizzard(solid), with `import solid from "@solidjs/vite-plugin"`. Pass it: plugins: [gizzard(solid)]';

/**
 * The Vite plugin for an application that renders Gizzard islands: `gizzard(solid)`, where `solid` is the default
 * export of `@solidjs/vite-plugin`. It applies that plugin with server rendering on, so do not add it a second time.
 * One `vite build` writes two bundles:
 *
 * - the browser bundle, from the application's own entry, with one chunk per island and a manifest;
 * - the server bundle, `server.mjs`, with its dependencies inside it, from the registry at
 *   `solid/gizzard.gen.ts` under the Vite root. It goes to `../priv/ssr`, and `Gizzard.SSR.Node` runs it.
 *
 * Vite's `environments.ssr.build` overrides where the server bundle comes from and goes to. The application's
 * top-level `build.rolldownOptions.input` stays the browser's alone. The development
 * server renders the same registry for `Gizzard.SSR.Vite`, for requests from this machine.
 */
export default function gizzard(solid: typeof solidPlugin): PluginOption {
  if (!solid) {
    throw new Error(missingSolid);
  }
  let entry = "";
  let registry: Rolldown.InputOption = "";

  return [
    solid({ ssr: true }),
    {
      name: "gizzard",
      config(config) {
        // What a plugin returns overrides the application's config, so only what it left unset is filled in.
        const server = config.environments?.["ssr"]?.build;
        registry =
          server?.rolldownOptions?.input ?? resolve(config.root ?? ".", "solid/gizzard.gen.ts");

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
                // An error thrown while rendering then names the line of the component.
                sourcemap: true,
                // The browser asks Phoenix for these, never the server bundle.
                copyPublicDir: false,
                rolldownOptions: {
                  output: { entryFileNames: "server.mjs", codeSplitting: false },
                },
              },
            },
          },
        };
      },
      // Vite merges the application's top-level `build` into every environment, and merges lists by joining them.
      // The browser's entries are a list in `phoenix_vite`'s configuration, so the input is set after that merge.
      configEnvironment(name, environment) {
        if (name === "ssr") {
          environment.build ??= {};
          environment.build.rolldownOptions ??= {};
          environment.build.rolldownOptions.input = registry;
        }
      },
      configResolved(config) {
        const input: unknown = config.environments["ssr"]?.build.rolldownOptions.input;
        entry = isPath(input) ? input : "";
      },
      configureServer(server) {
        survive();
        server.middlewares.use((request, response, next) => {
          if (request.url !== ENDPOINT) {
            next();
            return;
          }
          void answer(server, entry, request, response);
        });
      },
    },
  ];
}
