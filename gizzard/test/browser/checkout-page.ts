// What the specs of the checkout page share: its controls, and what its server says about itself.
import { test } from "@playwright/test";
import type { Page } from "@playwright/test";

export interface Saved {
  email: string;
  note: string | null;
  count: number | null;
  due: string | null;
  express: boolean;
  size: string | null;
  country: string | null;
  tags: Array<string>;
  city: string | null;
  lines: Array<[string, number | null]>;
  /** The labels of each line's parts. */
  parts: Array<Array<string>>;
  /** The name that each line was submitted with, and the length of its pin. */
  pins: Array<[string, number]>;
  password_length: number;
  files: Array<string>;
  /** Which record it was: the first one, or the other that the server put in its place. */
  shown: "first" | "other";
}

interface Server {
  changes: number;
  last: { target?: Array<string>; f?: { email?: string; note?: string } };
  saves: Array<Saved>;
  refused: boolean;
  /** How many changes have crashed the LiveView that has this record. */
  crashes: number;
}

export async function server(page: Page): Promise<Server> {
  const value: unknown = JSON.parse((await page.locator("#server").textContent()) ?? "{}");
  // oxlint-disable-next-line typescript/no-unsafe-type-assertion -- the test page wrote this text
  return value as Server;
}

export const saved = async (page: Page): Promise<Saved | undefined> =>
  (await server(page)).saves.at(-1);

export const control = (page: Page, name: string) =>
  page.locator(`solid-island [name="f[${name}]"]:not([type=hidden])`);
export const error = (page: Page, id: string) => page.locator(`#f_${id}_error`);
export const lines = (page: Page) => page.locator("solid-island fieldset.line");
export const names = (page: Page) => lines(page).locator("input.name");
export const line = (page: Page, index: number) => lines(page).nth(index);
export const pin = (page: Page, index: number) => line(page, index).locator("input.pin");
export const state = (page: Page) => page.locator("#state");

// All in one look, so that a row that is removed meanwhile is not waited for.
export const values = (inputs: ReturnType<typeof names>): Promise<Array<string>> =>
  inputs.evaluateAll((all: Array<HTMLInputElement>) => all.map((input) => input.value));

/**
 * Waits until a disconnect is over. In Firefox, clients of Phoenix 1.7 can lose a connect that comes before that.
 */
export const socket = (page: Page, call: "connect" | "disconnect") =>
  page.evaluate(
    (method) =>
      new Promise<void>((resolve) => {
        if (method === "disconnect") {
          window.liveSocket.disconnect(resolve);
        } else {
          window.liveSocket.connect();
          resolve();
        }
      }),
    call,
  );

/**
 * The query that gives this test one record, for the server render, the join and each rejoin. Without it, each of them
 * makes a record of its own, and what was typed for the last one is dropped.
 */
export const oneRecord = (): string => `key=${test.info().testId}`;

/** Pushes an event of the page's own, at once and without moving the focus: a change that the user did not make. */
export const push = (page: Page, event: string, params: Record<string, string> = {}) =>
  page.evaluate(
    ([name, carried]) => {
      const from = document.querySelector("#poke");
      if (from !== null) {
        const command = ["push", { event: name, value: { params: carried } }];
        window.liveSocket.execJS(from, JSON.stringify([command]));
      }
    },
    [event, params] as const,
  );
