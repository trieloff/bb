import assert from "node:assert/strict";
import { test } from "node:test";
import { devicesFor, planFor } from "./nightly.mjs";

test("takes the iPhone by itself, and others only if asked", () => {
  assert.deepEqual(devicesFor(), ["phone"]);
  assert.deepEqual(devicesFor("pad"), ["pad"]);
  assert.equal(devicesFor("all").length, 5);
  assert.throws(() => devicesFor("vision"), /no device vision/u);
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
