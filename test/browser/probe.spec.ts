// The island's props equal the server's: after any sequence of changes, under a form lock, and across a
// rejoin or a crash. The page prints the server's values itself, without Gizzard, and each island is compared
// with them.
import type { Page } from "@playwright/test";

import type { Json } from "../../assets/json";
import type { ProbeProps } from "../support/assets/solid/gizzard.gen";
import { expect, open, test } from "./fixtures";

interface Truth {
  step: number;
  props: ProbeProps;
}

type Op = [name: string, ...args: Array<Json>];

const TEXTS = [
  "",
  "plain",
  `"quoted" & 'single'`,
  "</solid-island><script>alert(1)</script>",
  "&quot;",
  "ünï 🎉 \u2028 x",
  "line\nbreak\ttab",
  String.raw`\u0022`,
  "null",
  "a|b",
  "  spaced  ",
];

async function readTruth(page: Page): Promise<Truth> {
  const truth: Truth = JSON.parse((await page.locator("#truth").textContent()) ?? "");
  return truth;
}

// What an island shows of its props: as JSON, and as ordinary DOM.
async function readShown(page: Page, id: string) {
  const host = page.locator(`#${id}`);
  const json: ProbeProps = JSON.parse((await host.getByTestId("json").textContent()) ?? "null");
  return {
    json,
    scalars: await host.locator("dd").allTextContents(),
    items: await host.locator("[data-testid=items] li").allTextContents(),
    open: await host.locator("[data-testid=open] li").allTextContents(),
  };
}

function expectedShown(props: ProbeProps): Awaited<ReturnType<typeof readShown>> {
  const { user } = props;
  return {
    json: props,
    scalars: [
      props.currency,
      String(props.count),
      String(props.ratio),
      String(props.flag),
      props.mode,
      props.note ?? "-",
      user === null ? "-" : `${user.id}:${user.name}`,
      user?.address.city ?? "-",
      user?.address.zip ?? "-",
      props.title,
      props.tags.join(","),
    ],
    items: props.items.map((item) => `${item.id}|${item.name}|${item.qty}|${item.tags.join(",")}`),
    open: props.open_items.map((item) => `${item.id}|${item.name}`),
  };
}

async function expectIslandsToShow(page: Page, { step, props }: Truth, context = "") {
  for (const id of ["named", "spread"]) {
    expect(await readShown(page, id), `#${id} ${context}`).toEqual(expectedShown(props));
  }
  await expect(page.locator("#named")).toHaveClass(`probe step-${step % 3}`);
}

// Asks the LiveView to run the operations, without waiting for them.
async function send(page: Page, ops: ReadonlyArray<Op>) {
  await page.evaluate((json) => {
    const button = document.querySelector<HTMLButtonElement>("#op");
    button?.setAttribute("phx-value-ops", json);
    button?.click();
  }, JSON.stringify(ops));
}

// Runs the operations and waits for the last of them to reach the page.
async function apply(page: Page, ops: ReadonlyArray<Op>): Promise<Truth> {
  const { step } = await readTruth(page);
  await send(page, ops);
  await expect.poll(async () => (await readTruth(page)).step).toBe(step + ops.length);
  return readTruth(page);
}

// mulberry32: the same seed gives the same sequence of operations.
function seeded(seed: number): () => number {
  let state = seed;
  return () => {
    state = Math.trunc(state + 0x6d_2b_79_f5);
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = Math.trunc(t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4_294_967_296;
  };
}

function operations(seed: number) {
  const random = seeded(seed);
  const int = (below: number) => Math.floor(random() * below);
  const pick = <T>(values: ReadonlyArray<T>): T => values[int(values.length)]!;
  const text = () => pick(TEXTS);
  const orNull = () => (int(3) === 0 ? null : text());
  const row = (id: string) => ({
    id,
    name: text(),
    qty: int(3),
    tags: Array.from({ length: int(3) }, text),
  });
  const removed: Array<string> = [];
  let added = 0;

  // Operations that stay valid whatever ran before them.
  const assign = (): Op =>
    pick<() => Op>([
      () => ["set", "currency", text()],
      () => [
        "set",
        "count",
        pick([0, -1, int(1e9), Number.MAX_SAFE_INTEGER, -Number.MAX_SAFE_INTEGER]),
      ],
      () => ["set", "ratio", pick([0.5, -2.25, 3, 1e21, int(100) / 8])],
      () => ["set", "flag", random() < 0.5],
      () => ["set", "mode", pick(["idle", "busy", "done"])],
      () => ["set", "note", orNull()],
      () => ["set", "title", text()],
      () => ["set", "tags", Array.from({ length: int(4) }, text)],
      () => [
        "user",
        int(4) === 0
          ? null
          : { id: 1 + int(3), name: text(), address: { city: text(), zip: orNull() } },
      ],
      () => ["city", text()],
      () => ["noop"],
    ])();

  // Operations on the keyed list: gain, lose, change and reorder rows.
  const onRows = (items: ProbeProps["items"]): Op => {
    const ids = items.map((item) => item.id);
    const kind = ids.length === 0 ? "add" : pick(["add", "remove", "patch", "order", "items"]);
    switch (kind) {
      case "add": {
        // Sometimes a row that was removed earlier comes back.
        const id = removed.length > 0 && int(3) === 0 ? removed.pop()! : `n${(added += 1)}`;
        return ["add", int(ids.length + 1), row(id)];
      }
      case "remove": {
        const id = pick(ids);
        removed.push(id);
        return ["remove", id];
      }
      case "patch": {
        return [
          "patch",
          pick(ids),
          pick<Json>([{ name: text() }, { qty: int(5) }, { tags: [text()] }]),
        ];
      }
      case "order": {
        return [
          "order",
          ids
            .map((id) => ({ id, at: random() }))
            .sort((a, b) => a.at - b.at)
            .map(({ id }) => id),
        ];
      }
      default: {
        removed.push(...ids);
        return ["items", Array.from({ length: int(4) }, () => row(`n${(added += 1)}`))];
      }
    }
  };

  return (props: ProbeProps): Array<Op> => {
    if (int(6) === 0) {
      return [assign(), assign(), assign()];
    }
    return [random() < 0.5 ? assign() : onRows(props.items)];
  };
}

test("after any sequence of assign changes, the island's props equal the server's", async ({
  page,
}) => {
  const seed = Number(process.env["GIZZARD_SEED"] ?? Math.floor(Math.random() * 2 ** 31));
  const next = operations(seed);
  await open(page, "/probe");
  await expect(page.locator("#named [data-testid=connected]")).toHaveText("online");

  try {
    let truth = await readTruth(page);
    await expectIslandsToShow(page, truth);
    for (let round = 0; round < 80; round += 1) {
      const ops = next(truth.props);
      truth = await apply(page, ops);
      await expectIslandsToShow(page, truth, `after round ${round}: ${JSON.stringify(ops)}`);
    }
  } catch (error) {
    throw new Error(`failed with seed ${seed}. Rerun with GIZZARD_SEED=${seed}`, { cause: error });
  }
  // Fields that no type declares.
  expect(await page.content()).not.toContain("SECRET");
});

// Whether LiveView is holding this island's patches back.
const locked = (page: Page) =>
  page.evaluate(() => document.querySelector("#named")?.closest("[data-phx-ref-lock]") !== null);

// Makes LiveView lock the form: the server is busy with `ops` when the form's change event arrives.
async function changeUnderLock(page: Page, ops: ReadonlyArray<Op>) {
  await send(page, [["sleep", 1000], ...ops, ["sleep", 500]]);
  // The LiveView must have taken the operations before the form's event reaches it.
  await page.waitForTimeout(100);
  await page.locator("#native").pressSequentially("z");
  expect(await locked(page)).toBe(true);
}

// What the island holds at the moment the server's `count` reaches `count` on the page. It is read by an
// observer in the page, in the task of the patch itself, so no unlock can come between the two.
const whenCountArrives = (page: Page, count: number) =>
  page.evaluate(
    (expected) =>
      new Promise<{ locked: boolean; island: string }>((resolve) => {
        const truth = document.querySelector("#truth")!;
        const observer = new MutationObserver(() => {
          if (truth.textContent?.includes(`"count":${expected}`)) {
            observer.disconnect();
            resolve({
              locked: document.querySelector("#named")?.closest("[data-phx-ref-lock]") !== null,
              island: document.querySelector("#named [data-testid=json]")?.textContent ?? "",
            });
          }
        });
        observer.observe(truth, { subtree: true, childList: true, characterData: true });
      }),
    count,
  );

test("two prop changes while a surrounding phx-change form is locked", async ({ page }) => {
  await open(page, "/probe?form=1");
  const before = await readTruth(page);
  const arrival = whenCountArrives(page, 7);

  await changeUnderLock(page, [
    ["set", "currency", "GBP"],
    ["set", "count", 7],
  ]);

  // The server's values are printed outside the form, so they show at once. The island waits for the lock.
  const held = await arrival;
  expect(held.locked).toBe(true);
  expect(JSON.parse(held.island)).toEqual(before.props);

  await expect.poll(() => locked(page)).toBe(false);
  await expect.poll(async () => (await readTruth(page)).step).toBe(4);
  await expectIslandsToShow(page, await readTruth(page));
});

const newRow: Op = ["add", 0, { id: "new", name: "added", qty: 2, tags: [] }];

// A new LiveView process mounts afresh. The island stays, and takes the new process's values.
async function expectRejoin(page: Page, interrupt: () => Promise<void>) {
  const pid = await page.locator("#pid").textContent();
  const island = await page.locator("#named section").elementHandle();

  await interrupt();

  await expect(page.locator("#pid")).not.toHaveText(pid ?? "", { timeout: 15_000 });
  await expect(page.locator("#named [data-testid=connected]")).toHaveText("online");
  await expect.poll(() => locked(page)).toBe(false);
  await expectIslandsToShow(page, await readTruth(page), "after the rejoin");
  expect(await island?.evaluate((element) => element.isConnected)).toBe(true);
  await expectIslandsToShow(page, await apply(page, [newRow]), "after a later change");
}

for (const [situation, path] of [
  ["", "/probe"],
  [" while a form is locked", "/probe?form=1"],
] as const) {
  test(`rejoin after disconnect${situation}`, async ({ page }) => {
    await open(page, path);
    await apply(page, [["set", "currency", "USD"], newRow]);

    await expectRejoin(page, async () => {
      if (path.includes("form")) {
        await changeUnderLock(page, [["set", "count", 7]]);
      }
      await page.evaluate(() => {
        window.liveSocket.disconnect();
      });
      await expect(page.locator("#named [data-testid=connected]")).toHaveText("offline");
      await page.evaluate(() => {
        window.liveSocket.connect();
      });
    });
  });

  test(`LiveView crash and remount${situation}`, async ({ page }) => {
    await open(page, path);
    await apply(page, [["set", "currency", "USD"], newRow]);

    await expectRejoin(page, async () => {
      if (path.includes("form")) {
        await changeUnderLock(page, [["crash"]]);
      } else {
        await send(page, [["crash"]]);
      }
    });
  });
}
