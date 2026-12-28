import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  flockState,
  type CoordinatorLine,
  type FlockState,
  type Queue,
} from "../src/flock.js";
import type { Work } from "../src/water.js";
import { alertFor, start, update } from "../src/payload.js";
import { entry, NOW, queue } from "./helpers.js";

const { now, coordinators, work, water, backlog, samples } = JSON.parse(
  readFileSync(new URL("../samples/states.json", import.meta.url), "utf8"),
) as {
  now: number;
  coordinators: { id: string; hours: (number | null)[] }[];
  work: Work;
  water: string;
  backlog: number;
  samples: {
    name: string;
    queue: Queue;
    working: string[];
    state: FlockState;
  }[];
};

const many = (count: number): CoordinatorLine[] =>
  Array.from({ length: count }, (_, index) => ({
    id: `thr_${String(index)}`,
    hours: Array.from({ length: 14 }, (_, day) => day + 0.5),
    isWorking: false,
  }));
const family = "👩‍👩‍👧‍👦";

describe("what the Live Activity shows", () => {
  it.each(samples)("says the same as the app: $name", (sample) => {
    const lines = coordinators.map(({ id, hours }) => ({
      id,
      hours,
      isWorking: sample.working.includes(id),
    }));
    const state = flockState(sample.queue, lines, now, work);
    expect(JSON.parse(JSON.stringify(state))).toEqual({
      ...sample.state,
      water,
      backlog,
    });
    const before = flockState(sample.queue, lines, now);
    expect(JSON.parse(JSON.stringify(before))).toEqual(sample.state);
  });

  it("fits in what Apple passes on, whatever comes", () => {
    const words = family.repeat(200);
    const worst = entry("worst", {
      short: null,
      text: words,
      coordinator: { threadId: "thr_0", title: words },
      options: [{ value: words, label: "Yes" }],
      recommended: words,
    });
    const alert = alertFor(worst);
    for (const [entries, count] of [
      [[worst], 100],
      [[worst], 0],
      [[entry("plain")], 100],
    ] as const) {
      const state = flockState(queue([...entries]), many(count), NOW, work);
      for (const body of [
        update(state, null),
        update(state, alert),
        start(state, alert, "server-one"),
      ])
        expect(Buffer.byteLength(body)).toBeLessThanOrEqual(4096);
    }
    const plain = flockState(queue([entry("plain")]), many(100), NOW, work);
    expect(JSON.parse(update(plain, null)).aps["content-state"]).toEqual(
      JSON.parse(JSON.stringify(plain)),
    );
  });
});
