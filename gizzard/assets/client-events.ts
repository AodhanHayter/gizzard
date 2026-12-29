// What one island says to the server, and the commands it runs through LiveView's hook.
import {
  failed,
  jsNotReady,
  notInLiveView,
  notWired,
  pushFailed,
  removedIsland,
  targetCount,
} from "./diagnostics.js";
import { closestLock, hostState, inLiveView, partId } from "./host.js";
import type { Commands, HookContext, PushTarget } from "./host.js";
import type { Json, Payload } from "./json.js";
import { describeHost, report } from "./report.js";

// What LiveView gives a push before it gives up, so a call does not wait longer than that for the join.
const JOIN_TIMEOUT_MS = 30_000;

// How often to look whether changes are still held back. Nothing tells when they no longer are.
const HELD_POLL_MS = 10;

// The class that LiveView keeps on an element that pushed an event until every one is acknowledged, such as
// `phx-change-loading` on a form. The changes to what is inside are shown only then.
const LOADING = /^phx-[a-z]+-loading$/u;

const isLoading = (el: Element): boolean =>
  Array.from(el.classList).some((name) => LOADING.test(name));

// While a live link is pending, LiveView keeps the changes of the main LiveView back, and not the replies.
// Nothing public says so: `phx:page-loading-start` is not sent for the browser's back button.
function linkIsPending(host: Element): boolean {
  return hostState(host).hook?.liveSocket.hasPendingLink?.() === true;
}

// Resolves once the changes that LiveView holds back, under a lock or for a link, have reached the island, or once
// there is nothing to wait for: the island is gone, or the connection is.
async function applied(host: Element): Promise<void> {
  const held = () =>
    host.isConnected &&
    hostState(host).online &&
    (closestLock(host, isLoading) !== undefined || linkIsPending(host));
  if (!held()) {
    return;
  }
  await new Promise<void>((resolve) => {
    const timer = setInterval(() => {
      if (!held()) {
        clearInterval(timer);
        resolve();
      }
    }, HELD_POLL_MS);
  });
}

/** LiveView's hook on the host, once it has mounted it. `undefined`: the island was removed first. */
async function hooked(host: Element): Promise<HookContext | undefined> {
  const state = hostState(host);
  if (state.hook !== undefined) {
    return state.hook;
  }
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    return await new Promise<HookContext | undefined>((resolve, reject) => {
      const answer = (hook: HookContext | undefined) => {
        resolve(hook);
      };
      state.waiting.add(answer);
      timer = setTimeout(() => {
        state.waiting.delete(answer);
        reject(new Error(`the LiveView did not join within ${JOIN_TIMEOUT_MS / 1000} s`));
      }, JOIN_TIMEOUT_MS);
    });
  } finally {
    clearTimeout(timer);
  }
}

// What one push got: the reply, or a target that did not match one element.
type Outcome = { reply: Json } | { targets: number };

// Gives up, with the reason, if the LiveView disconnects before `attempt` settles.
async function unlessLost(host: Element, attempt: Promise<Outcome>): Promise<Outcome> {
  const { lost } = hostState(host);
  let lose: (() => void) | undefined;
  const disconnected = new Promise<never>((_resolve, reject) => {
    lose = () => {
      reject(new Error("the LiveView disconnected"));
    };
    lost.add(lose);
  });
  try {
    return await Promise.race([attempt, disconnected]);
  } finally {
    if (lose !== undefined) {
      lost.delete(lose);
    }
  }
}

// Pushes once the hook is there, and settles with the reply, or with why there is none.
async function send(
  host: HTMLElement,
  event: string,
  attempt: (hook: HookContext) => Promise<Outcome>,
  target?: string,
): Promise<Json> {
  const island = describeHost(host);
  if (!host.isConnected) {
    throw new Error(removedIsland(island, event));
  }
  if (!inLiveView(host)) {
    throw new Error(notInLiveView(island, event));
  }
  const failure = (cause: unknown) =>
    new Error(pushFailed(island, event, String(cause).replace(/^Error: /u, "")), { cause });

  let hook: HookContext | undefined;
  try {
    hook = await hooked(host);
  } catch (error) {
    throw failure(error);
  }
  if (hook === undefined) {
    throw new Error(removedIsland(island, event));
  }
  let result: Outcome;
  try {
    result = await unlessLost(host, attempt(hook));
  } catch (error) {
    throw failure(error);
  }
  if ("targets" in result) {
    throw new Error(targetCount(island, event, target ?? "", result.targets));
  }

  await applied(host);
  return result.reply;
}

export async function pushEvent(
  host: HTMLElement,
  event: string,
  payload: Payload = {},
): Promise<Json> {
  return send(host, event, async (hook) => ({
    reply: (await hook.pushEvent(event, payload)) ?? null,
  }));
}

export async function pushEventTo(
  host: HTMLElement,
  target: PushTarget,
  event: string,
  payload: Payload = {},
): Promise<Json> {
  return send(
    host,
    event,
    async (hook) => {
      const results = await hook.pushEventTo(target, event, payload);
      const [only, ...others] = results;
      if (only === undefined || others.length > 0) {
        return { targets: results.length };
      }
      if (only.status === "rejected") {
        throw new Error(String(only.reason).replace(/^Error: /u, ""));
      }
      return { reply: only.value.reply ?? null };
    },
    String(target),
  );
}

/** `props.on_<name>`: the name of the LiveView event, and its target, are read when it is called. */
export async function callEvent(
  host: HTMLElement,
  name: string,
  payload: Payload = {},
): Promise<Json> {
  const event = host.getAttribute(`data-e-${name}`);
  if (event === null) {
    throw new Error(notWired(describeHost(host), name));
  }
  const target = host.dataset["target"];
  return target === undefined
    ? pushEvent(host, event, payload)
    : pushEventTo(host, target, event, payload);
}

/** Runs `use` with the hook as soon as there is one. Nobody waits for it, so a failure is logged. */
export async function withHook(host: HTMLElement, use: (hook: HookContext) => void): Promise<void> {
  try {
    const hook = await hooked(host);
    if (hook !== undefined) {
      use(hook);
    }
  } catch (error) {
    report(failed(describeHost(host)), error);
  }
}

/**
 * Gives files to the island's own `live_file_input` of the upload `name`. LiveView looks for it by name in what it is
 * given: a LiveView can have others of that name, in its components, and then takes none.
 */
export async function uploadFiles(
  host: HTMLElement,
  name: string,
  files: Array<File>,
): Promise<void> {
  await withHook(host, (hook) => {
    hook.uploadTo(document.getElementById(partId(host, "_form")) ?? host, name, files);
  });
}

export function commands(host: HTMLElement): Commands {
  const { hook } = hostState(host);
  if (hook === undefined) {
    throw new Error(jsNotReady(describeHost(host)));
  }
  return hook.js();
}
