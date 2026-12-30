import { beforeEach, describe, expect, it } from "vitest";
import type { Outcome, Push } from "../src/apns.js";
import type { Registration } from "../src/contract.js";
import { openDevices, type Devices } from "../src/devices.js";
import type { CoordinatorLine, Queue } from "../src/flock.js";
import { createSender } from "../src/sender.js";
import {
  entry,
  kvInMemory,
  MINUTE,
  NOW,
  queue,
  registration,
  tokenOf,
} from "./helpers.js";
import type { Work } from "../src/water.js";

let kv: ReturnType<typeof kvInMemory>;
let devices: Devices;
let sender: ReturnType<typeof createSender>;
let time: number;
let waits: Queue;
let lines: CoordinatorLine[];
let work: Work | null;
let looks: number;
let pushes: (Push & { minute: number })[];
let answer: (push: Push) => Outcome;
let isDown: boolean;

const line = (hours: number, isWorking = false): CoordinatorLine => ({
  id: "thr_harbor",
  hours: [hours],
  isWorking,
});
const holding = (id: string, changes = {}) =>
  entry(id, { waiting: 2, ...changes });
const stuck = (id: string) => holding(id, { kind: "stuck", waiting: 0 });

async function open() {
  devices = await openDevices(kv);
  sender = createSender({
    devices,
    now: () => time,
    look: async () => {
      looks += 1;
      if (isDown) throw new Error("No answer");
      return { queue: waits, coordinators: lines, work };
    },
    send: async (all) => {
      for (const push of all)
        pushes.push({ ...push, minute: (time - NOW) / MINUTE });
      return all.map(answer);
    },
  });
}

async function pass(minutes: number) {
  const end = time + minutes * MINUTE;
  while (time < end) {
    time += Math.min(await sender.round(), end - time);
  }
  await sender.round();
}

const register = (changes: Partial<Registration> = {}) =>
  devices.register(registration(changes), time);
const apsOf = ({ body }: Push) => JSON.parse(body).aps;
const minutes = () => pushes.map(({ minute }) => minute);
const aloud = () => pushes.filter((push) => "alert" in apsOf(push));

beforeEach(async () => {
  kv = kvInMemory();
  time = NOW;
  waits = queue([entry("one")]);
  lines = [line(3)];
  work = null;
  looks = 0;
  pushes = [];
  answer = () => ({ kind: "sent" });
  isDown = false;
  await open();
});

describe("when the sender sends", () => {
  it("leaves the server alone as long as nobody asked for anything", async () => {
    await pass(60);
    expect(looks).toBe(0);
    expect(pushes).toEqual([]);
  });

  it("only says that it's still there while nothing changes", async () => {
    await register();
    await pass(29);
    expect(minutes()).toEqual([0, 10, 20]);
    expect(pushes.every(({ priority }) => priority === 5)).toBe(true);
    expect(aloud()).toEqual([]);
  });

  it("counts for each device only what's for it", async () => {
    const small = (id: string, devices?: string[]) =>
      entry(id, { kind: "loose", devices: devices ?? null });
    waits = queue([
      small("any"),
      small("none", []),
      small("mac", ["mac"]),
      small("watch", ["watch"]),
      small("ipad", ["ipad", "mac"]),
      small("new", ["ring"]),
    ]);
    const kinds = ["iphone", "ipad", "vision", undefined, "mac"] as const;
    for (const [index, kind] of kinds.entries())
      await register({
        device: `device-${String(index)}`,
        activity: tokenOf(String(index)),
        ...(kind && { kind }),
      });
    await sender.round();
    const things = pushes.map(({ token, body }) => [
      token[0],
      JSON.parse(body).aps["content-state"].card.things,
    ]);
    expect(things).toEqual([
      ["0", 3],
      ["1", 3],
      ["2", 2],
      ["3", 6],
      ["4", 4],
    ]);
  });

  it("sends the water along, but not for its own sake", async () => {
    const opened = (at: number) => ({
      start: NOW - 90 * MINUTE,
      groups: [
        { issues: [0, -1, at, -1], pulls: [], dropped: [], threads: [] },
      ],
    });
    work = opened(30);
    await register();
    await sender.round();
    work = opened(60);
    await pass(9);
    expect(minutes()).toEqual([0]);
    await pass(1);
    const shown = pushes.map((push) => apsOf(push)["content-state"]);
    expect(shown.map(({ backlog }) => backlog)).toEqual([2, 2]);
    expect(shown[0].water).not.toBe(shown[1].water);
  });

  it("bundles what changes into one a minute", async () => {
    await register();
    await pass(1);
    pushes = [];
    for (let count = 1; count <= 10; count += 1) {
      waits = queue(Array.from({ length: count }, (_, id) => entry(`q${id}`)));
      await sender.round();
      time += 30_000;
    }
    expect(minutes()).toEqual([1, 2, 3, 4, 5]);
  });

  it("takes its time with what's only a line or a dot", async () => {
    await register();
    await sender.round();
    lines = [line(5, true)];
    await pass(9);
    expect(minutes()).toEqual([0, 5]);
  });

  it("waits while an answer can still be taken back", async () => {
    await register();
    waits = queue([entry("two")], { held: [{ sendsAt: NOW + 5000 }] });
    expect(await sender.round()).toBe(6000);
    expect(pushes).toEqual([]);
    time += 6000;
    await sender.round();
    expect(pushes).toHaveLength(1);
  });

  it("goes on after the Mac slept, and with what is so now", async () => {
    await register();
    await sender.round();
    time += 9 * 60 * MINUTE;
    waits = queue([entry("morning")]);
    await sender.round();
    expect(minutes()).toEqual([0, 540]);
    expect(apsOf(pushes[1]!)).toMatchObject({
      timestamp: time / 1000,
      "stale-date": time / 1000 + 900,
      "content-state": { card: { id: "morning" } },
    });
  });

  it("remembers over a restart what it sent", async () => {
    await register();
    await sender.round();
    await open();
    time += 5 * MINUTE;
    await sender.round();
    expect(pushes).toHaveLength(1);
  });

  it("sends nothing while bb-decisions is away, and says so", async () => {
    await register();
    isDown = true;
    await pass(5);
    expect(pushes).toEqual([]);
    expect(sender.status().problem).toBe("Decisions: No answer");
    isDown = false;
    await sender.round();
    expect(pushes).toHaveLength(1);
    expect(sender.status().problem).toBeNull();
  });
});

describe("the sound", () => {
  it("comes once for a question that holds up workers", async () => {
    await register();
    await sender.round();
    waits = queue([entry("one"), holding("two")]);
    await pass(30);
    expect(aloud()).toHaveLength(1);
    expect(aloud()[0]).toMatchObject({ priority: 10, minute: 1 });
    expect(apsOf(aloud()[0]!).alert).toEqual({
      title: "Harbor asks",
      body: "Which teal?",
      sound: "default",
    });
  });

  it("comes for a coordinator that stands still", async () => {
    await register();
    await sender.round();
    waits = queue([stuck("still")]);
    await pass(2);
    expect(apsOf(aloud()[0]!).alert.title).toBe("Harbor is stuck");
  });

  it("doesn't come for what holds nobody up, or waited before", async () => {
    waits = queue([holding("before"), stuck("long ago")]);
    await register();
    await pass(3);
    waits = queue([
      holding("before"),
      stuck("long ago"),
      entry("idle"),
      entry("ready", { kind: "ready", waiting: 4 }),
    ]);
    await pass(3);
    expect(aloud()).toEqual([]);
  });

  it("doesn't come again for an answer taken back, or after a restart", async () => {
    await register();
    await sender.round();
    waits = queue([holding("two")]);
    await pass(2);
    waits = queue([]);
    await pass(2);
    await open();
    waits = queue([holding("two")]);
    await pass(2);
    expect(aloud()).toHaveLength(1);
  });

  it("comes once for several at a time", async () => {
    await register();
    await sender.round();
    waits = queue([holding("two"), holding("three"), stuck("four")]);
    await pass(5);
    expect(aloud()).toHaveLength(1);
  });

  it("comes later if Apple didn't take it", async () => {
    await register();
    await sender.round();
    waits = queue([holding("two")]);
    answer = () => ({ kind: "later", reason: "ServiceUnavailable" });
    await pass(2);
    answer = () => ({ kind: "sent" });
    pushes = [];
    await pass(5);
    expect(aloud()).toHaveLength(1);
  });
});

describe("starting one from here", () => {
  it("starts one only for what has a sound, and one in eight hours", async () => {
    await register({ activity: null });
    await pass(5);
    expect(pushes).toEqual([]);
    waits = queue([holding("two")]);
    await pass(5);
    waits = queue([holding("two"), holding("three")]);
    await pass(60);
    expect(pushes).toHaveLength(1);
    expect(pushes[0]?.token).toBe(tokenOf("a"));
    expect(apsOf(pushes[0]!)).toMatchObject({
      event: "start",
      "attributes-type": "FlockAttributes",
      attributes: {
        serverID: "server-one",
        startedAt: (NOW + 5 * MINUTE) / 1000,
      },
      "input-push-token": 1,
      alert: { title: "Harbor asks" },
    });
    waits = queue([holding("four")]);
    await pass(8 * 60);
    expect(pushes).toHaveLength(1);
    waits = queue([holding("five")]);
    await pass(2);
    expect(pushes).toHaveLength(2);
  });

  it("goes on with the new one's token", async () => {
    await register({ activity: null });
    await sender.round();
    waits = queue([holding("two")]);
    await sender.round();
    await register({ activity: tokenOf("d") });
    await sender.round();
    expect(pushes.map(({ token }) => token)).toEqual([
      tokenOf("a"),
      tokenOf("d"),
    ]);
    expect(aloud()).toHaveLength(1);
  });
});

describe("tokens", () => {
  it("forgets one that Apple doesn't know any more, and no other", async () => {
    await register({ widgets: tokenOf("c") });
    await register({ device: "device-two", activity: tokenOf("e") });
    answer = ({ token }) =>
      token === tokenOf("b")
        ? { kind: "gone", reason: "Unregistered" }
        : { kind: "sent" };
    await pass(30);
    const [one, two] = devices.all(time);
    expect(one).toMatchObject({
      activity: null,
      start: tokenOf("a"),
      widgets: tokenOf("c"),
    });
    expect(two?.activity).toBe(tokenOf("e"));
    expect(pushes.filter(({ token }) => token === tokenOf("b"))).toHaveLength(
      1,
    );
  });

  it("keeps one that came while the old one was refused", async () => {
    await register();
    const newer = tokenOf("f");
    const ask = sender.round();
    answer = () => ({ kind: "gone", reason: "Unregistered" });
    await register({ activity: newer });
    await ask;
    expect(devices.all(time)[0]?.activity).toBe(newer);
  });

  it("gives Apple a rest after a refusal, for that server only", async () => {
    await register();
    await register({
      device: "device-two",
      environment: "development",
      activity: tokenOf("e"),
    });
    answer = ({ environment }) =>
      environment === "development"
        ? { kind: "refused", reason: "BadEnvironmentKeyInToken" }
        : { kind: "sent" };
    await pass(9);
    expect(
      pushes.filter(({ environment }) => environment === "development"),
    ).toHaveLength(1);
    waits = queue([entry("new")]);
    await sender.round();
    expect(pushes.at(-1)).toMatchObject({
      environment: "production",
      minute: 9,
    });
  });

  it("forgets a device that hasn't been heard for 30 days", async () => {
    await register();
    time += 31 * 24 * 60 * MINUTE;
    await sender.round();
    expect(pushes).toEqual([]);
  });

  it("has nothing left of a device that's gone", async () => {
    await register();
    expect(await devices.forget("device-one")).toBe(true);
    expect(await devices.forget("device-one")).toBe(false);
    await sender.round();
    expect(pushes).toEqual([]);
    expect(kv.stored.get("devices")).toBe("[]");
  });
});

describe("the widgets", () => {
  beforeEach(() =>
    register({ activity: null, start: null, widgets: tokenOf("c") }),
  );

  it("read anew when the queue is another, and not more than every 20 minutes", async () => {
    await pass(30);
    expect(pushes).toEqual([]);
    waits = queue([entry("two")]);
    await sender.round();
    waits = queue([entry("three")]);
    await pass(30);
    expect(minutes()).toEqual([30, 50]);
    expect(pushes[0]).toMatchObject({
      type: "widgets",
      token: tokenOf("c"),
      priority: 5,
      body: '{"aps":{"content-changed":true}}',
    });
  });

  it("read anew at once for what holds up workers", async () => {
    await sender.round();
    time += MINUTE;
    waits = queue([holding("two")]);
    await sender.round();
    expect(pushes).toMatchObject([
      { type: "widgets", priority: 10, minute: 1 },
    ]);
  });

  it("don't care for lines and counts", async () => {
    await sender.round();
    lines = [line(9, true)];
    waits = queue([entry("one")], { issues: 99 });
    await pass(60);
    expect(pushes).toEqual([]);
  });
});
