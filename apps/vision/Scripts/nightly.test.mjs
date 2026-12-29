import assert from "node:assert/strict";
import { test } from "node:test";
import { devicesFor, planFor } from "./nightly.mjs";

const DAY = 24 * 60 * 60 * 1000;

test("takes the large devices in turn, and the watches every night", () => {
  const nights = [0, 1, 2, 3, 4].map((day) => devicesFor("next", day * DAY));
  assert.deepEqual(
    nights.map(([large]) => large),
    ["phone", "duo", "pad", "vision", "phone"],
  );
  assert.ok(nights.every((devices) => devices.includes("ultra")));
  assert.deepEqual(devicesFor("", 0), nights[0]);
});

test("takes all of them or one if asked", () => {
  assert.equal(devicesFor("all", 0).length, 6);
  assert.deepEqual(devicesFor("pad", 0), ["pad"]);
  assert.throws(() => devicesFor("car", 0), /no device car/u);
});

test("builds only what the tests need", () => {
  const { builds, tests } = planFor(["pad", "watch"]);
  assert.deepEqual(builds, ["phone", "watch"]);
  assert.deepEqual(tests.at(0), {
    name: "iPad 1/6",
    build: "phone",
    tests: "pad --part 1/6",
    log: "pad-1",
  });
  assert.deepEqual(tests.at(-1), {
    name: "Apple Watch",
    build: "watch",
    tests: "watch",
    log: "watch",
  });
  assert.equal(new Set(tests.map(({ log }) => log)).size, tests.length);
});
