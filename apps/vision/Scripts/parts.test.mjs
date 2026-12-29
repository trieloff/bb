import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { test } from "node:test";
import { readPart, screenTestsIn, selectionOf } from "./parts.mjs";

const unitTests = "ShopTests";
const all = ["Adds", "Buys", "Pays", "Ships", "Wraps"].map(
  (name) => `SmokeTests/test${name}`,
);
const partsOf = (count, settings) =>
  Array.from({ length: count }, (_, index) =>
    selectionOf({
      ...{ named: [], all, unitTests, ...settings },
      part: { part: index + 1, of: count },
    }),
  );
const ranBy = ({ skip }) =>
  [unitTests, ...all].filter((one) => !skip.includes(one));

test("reads which part it is", () => {
  assert.deepEqual(readPart("2/3"), { part: 2, of: 3 });
  for (const text of ["0/3", "4/3", "2", "a/b", "1/0"])
    assert.throws(() => readPart(text), /is no part/u);
});

test("has each test in one part, and the unit tests in the first", () => {
  const parts = partsOf(3).map(ranBy);
  assert.deepEqual(parts.flat().sort(), [unitTests, ...all].sort());
  assert.ok(parts[0].includes(unitTests));
  assert.ok(parts.every((tests) => tests.length > 0));
});

test("shares out named tests, and says if a part has none", () => {
  const named = all.slice(0, 3);
  const parts = partsOf(2, { named });
  assert.deepEqual(parts.flatMap(({ only }) => only).sort(), named);
  assert.throws(() => partsOf(4, { named }), /no test in this part/u);
});

test("leaves out only what it's told to", () => {
  const leftOut = [all[1]];
  const rest = all.filter((one) => one !== all[1]);
  assert.deepEqual(
    partsOf(2, { leftOut }).map(ranBy).flat().sort(),
    [unitTests, ...rest].sort(),
  );
  assert.deepEqual(
    selectionOf({ named: [], all, leftOut, unitTests }).skip,
    leftOut,
  );
  assert.deepEqual(selectionOf({ named: all, all, leftOut, unitTests }), {
    only: rest,
    skip: leftOut,
  });
});

test("has the same tests in a part, whatever is left out", () => {
  const leftOut = [all[1]];
  const without = (tests) => tests.filter((one) => one !== all[1]);
  const [here, there] = [partsOf(2), partsOf(2, { leftOut })];
  assert.deepEqual(there.map(ranBy), here.map(ranBy).map(without));
  const named = all.slice(0, 4);
  assert.deepEqual(
    partsOf(2, { named, leftOut }).map(({ only }) => only),
    partsOf(2, { named }).map(({ only }) => without(only)),
  );
});

test("names no unit test where all are skipped, or Xcode would run the rest", () => {
  const unit = "CartTests/adds()";
  const parts = partsOf(2, { leftOut: [unit, all[1]] });
  assert.ok(parts[0].skip.includes(unit));
  assert.ok(!parts[1].skip.includes(unit));
  assert.ok(
    parts[1].skip.includes(unitTests) && parts[1].skip.includes(all[1]),
  );
});

test("finds the UI tests by their names", () => {
  const folder = mkdtempSync(path.join(os.tmpdir(), "bb-vision-parts-"));
  try {
    writeFileSync(
      path.join(folder, "Shop.swift"),
      "  func testPays() throws {}\n  func pays() {}\nfunc testBuys() {}\n",
    );
    assert.deepEqual(screenTestsIn(folder), [all[1], all[2]]);
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
});
