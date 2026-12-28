import { describe, expect, it } from "vitest";
import { waterOf, type Work } from "../src/water.js";
import { MINUTE, NOW } from "./helpers.js";

const DAY = 24 * 60;
const START = NOW - 100 * DAY * MINUTE;
const pairs = (spans: [ago: number, open: number][]) => {
  let last = 0;
  return spans.flatMap(([ago, open]) => {
    const opened = 100 * DAY - ago;
    const pair = [opened - last, open];
    last = opened;
    return pair;
  });
};
const workOf = (issues: [ago: number, open: number][]): Work => ({
  start: START,
  groups: [{ issues: pairs(issues), pulls: [], dropped: [], threads: [] }],
});
const momentsOf = (work: Work) => {
  const bytes = Buffer.from(waterOf(work, NOW)!.water, "base64");
  return Array.from({ length: bytes.length / 6 }, (_, moment) => [
    ...bytes.subarray(moment * 6, moment * 6 + 6),
  ]);
};

describe("the water", () => {
  it("lays what's open longest at the bottom", () => {
    const moments = momentsOf(
      workOf([
        [90 * DAY, -1],
        [2 * DAY, -1],
        [30, -1],
      ]),
    );
    expect(moments).toHaveLength(64);
    expect(moments[0]).toEqual([85, 85, 85, 85, 85, 85]);
    expect(moments.at(-1)).toEqual([255, 170, 170, 170, 85, 85]);
  });

  it("gives the last day a third of the width", () => {
    const moments = momentsOf(
      workOf([
        [DAY, -1],
        [3 * DAY, DAY],
      ]),
    );
    const wet = moments.map(([top]) => top! > 127);
    expect(wet.indexOf(true)).toBe(22);
    expect(wet.lastIndexOf(false)).toBe(42);
  });

  it("is there only if there was work this week", () => {
    expect(waterOf(workOf([]), NOW)).toBeNull();
    expect(waterOf(workOf([[30 * DAY, DAY]]), NOW)).toBeNull();
  });

  it("stays as small with thousands", () => {
    const crowd = workOf(
      Array.from({ length: 3500 }, (_, index) => [
        90 * DAY - index * 37,
        index % 3 === 0 ? -1 : 50 + index,
      ]),
    );
    const { water, backlog } = waterOf(crowd, NOW)!;
    expect(water).toHaveLength(512);
    expect(backlog).toBeGreaterThan(1100);
    for (const layers of momentsOf(crowd))
      expect(layers).toEqual([...layers].sort((one, other) => other - one));
  });
});
