import {
  createFakePluginHost,
  experimental_scanPublicSdkOnly,
} from "@get-bb/plugin-sdk/testing";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { afterEach, describe, expect, it, vi } from "vitest";
import { visionPush } from "../server.js";
import type { Queue } from "../src/flock.js";
import {
  entry,
  inPem,
  madeUpKey,
  queue,
  registration,
  standInForApple,
  tokenOf,
} from "./helpers.js";

const key = inPem(madeUpKey().privateKey);
const configured = { keyId: "KEY1234567", teamId: "TEAM123456", key };

const closing: (() => Promise<unknown>)[] = [];
afterEach(async () => {
  for (const close of closing.splice(0).reverse()) await close();
});

async function open(
  settings: Record<string, string>,
  hasWork = true,
  waits = queue([entry("one")]),
) {
  const apple = await standInForApple();
  closing.push(apple.close);
  const asked: string[] = [];
  const host = createFakePluginHost({
    pluginId: "vision-push",
    settings,
    sdk: {
      plugins: {
        callRpc: async ({
          method,
          pluginId,
        }: {
          method: string;
          pluginId: string;
        }) => {
          asked.push(`${pluginId}.${method}`);
          if (method === "listWork") {
            if (!hasWork) throw new Error("Unknown method");
            const spans = {
              issues: [0, -1],
              pulls: [],
              dropped: [],
              threads: [],
            };
            return {
              key: "one",
              readAt: 1,
              work: {
                start: Date.now() - 3_600_000,
                since: 0,
                groups: [spans],
                coordinators: [],
              },
            };
          }
          return method === "listQueue"
            ? waits
            : {
                coordinators: [
                  {
                    threadId: "thr_harbor",
                    isWorking: true,
                    metrics: { mttr: [3] },
                  },
                  { threadId: "thr_fern", metrics: null },
                ],
              };
        },
      },
    } as never,
  });
  await visionPush(apple.origins)(host.bb);
  closing.push(() => host.harness.lifecycle.dispose());
  return { ...host, apple, asked };
}

const shownIn = (body = "") => JSON.parse(body).aps["content-state"];

describe("the plugin", () => {
  it("sends to a phone that registered", async () => {
    const { harness, apple, asked } = await open(configured);
    await harness.behavior.callRpc("register", registration());
    harness.behavior.runService("sender");
    await vi.waitFor(() => expect(apple.heard).toHaveLength(1));
    expect(asked.sort()).toEqual([
      "decisions.listCoordinators",
      "decisions.listQueue",
      "decisions.listWork",
    ]);
    expect(shownIn(apple.heard[0]?.body).backlog).toBe(1);
    expect(apple.heard[0]?.path).toBe(`/3/device/${tokenOf("b")}`);
    await vi.waitFor(async () =>
      expect(await harness.behavior.callRpc("status", null)).toMatchObject({
        problem: null,
        sent: { silent: 1, aloud: 0, widgets: 0 },
        devices: [{ hasActivity: true, canStart: true, hasWidgets: false }],
      }),
    );
  });

  it("sends the rest without water from a Decisions that has none", async () => {
    const { harness, apple } = await open(configured, false);
    await harness.behavior.callRpc("register", registration());
    harness.behavior.runService("sender");
    await vi.waitFor(() => expect(apple.heard).toHaveLength(1));
    const shown = shownIn(apple.heard[0]?.body);
    expect(shown).toMatchObject({ waiting: 1, working: 3 });
    expect(shown).not.toHaveProperty("water");
  });

  it("tells nobody the tokens or the key", async () => {
    const { harness } = await open(configured);
    await harness.behavior.callRpc("register", registration());
    const status = JSON.stringify(
      await harness.behavior.callRpc("status", null),
    );
    const log = JSON.stringify(harness.logEntries);
    for (const secret of [tokenOf("a"), tokenOf("b"), key])
      expect(status + log).not.toContain(secret);
  });

  it("takes what the app sends", async () => {
    const { harness } = await open(configured);
    const sample = new URL("../samples/registration.json", import.meta.url);
    expect(
      await harness.behavior.callRpc(
        "register",
        JSON.parse(readFileSync(sample, "utf8")),
      ),
    ).toEqual({ ok: true });
  });

  it("counts what the app counts there, and everything for one that doesn't say", async () => {
    const file = new URL("../samples/by-device.json", import.meta.url);
    const sample = JSON.parse(readFileSync(file, "utf8")) as {
      queue: Queue;
      shown: Record<string, string[]>;
    };
    const { harness, apple } = await open(configured, true, sample.queue);
    const kinds = Object.keys(sample.shown);
    const devices = [...kinds.map((kind) => ({ kind })), {}];
    for (const [index, kind] of devices.entries())
      await harness.behavior.callRpc("register", {
        ...registration({
          device: `device-${String(index)}`,
          activity: tokenOf(String(index)),
        }),
        ...kind,
      });
    await expect(
      harness.behavior.callRpc("register", {
        ...registration({ device: "device-new" }),
        kind: "ring",
      }),
    ).rejects.toThrow();
    harness.behavior.runService("sender");
    await vi.waitFor(() => expect(apple.heard).toHaveLength(devices.length));
    const counted = apple.heard.map(({ path, body }) => [
      devices.findIndex((_, index) => path.endsWith(tokenOf(String(index)))),
      shownIn(body).card.things ?? 1,
    ]);
    expect(new Map(counted.map(([index, count]) => [index, count]))).toEqual(
      new Map([
        ...kinds.map((kind, index) => [index, sample.shown[kind]?.length]),
        [kinds.length, sample.queue.entries.length],
      ] as [number, number][]),
    );
  });

  it("takes no token that isn't one", async () => {
    const { harness } = await open(configured);
    for (const wrong of [
      { activity: "../../secret" },
      { app: "no topic\r\nx: y" },
      { device: "" },
    ])
      await expect(
        harness.behavior.callRpc("register", registration(wrong)),
      ).rejects.toThrow();
  });

  it("says what's missing until it has a key", async () => {
    const { harness } = await open({});
    expect(harness.needsConfigurationMessages).toEqual([
      "Set the key ID, the team ID and the push key.",
    ]);
    const { harness: wrong } = await open({ ...configured, key: "nonsense" });
    expect(wrong.needsConfigurationMessages).toEqual([
      "That isn't a push key from Apple (.p8).",
    ]);
  });

  it("uses only what a plugin may use", async () => {
    const found = await experimental_scanPublicSdkOnly(
      fileURLToPath(new URL("..", import.meta.url)),
      { allow: [/\/vitest\.shared\.js$/u] },
    );
    expect(found.violations).toEqual([]);
    expect(found.privateDependencies).toEqual([]);
  });
});
