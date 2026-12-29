import assert from "node:assert/strict";
import { mkdirSync, readdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { thisProcess } from "./queue.mjs";
import { clearOldRuns } from "./runs.mjs";
import { makeFolder } from "./temporary.mjs";

const runs = makeFolder("runs");

function make(name, note, ...logs) {
  mkdirSync(path.join(runs, name));
  if (note)
    writeFileSync(path.join(runs, name, "run.json"), JSON.stringify(note));
  for (const log of logs) writeFileSync(path.join(runs, name, log), "");
}

test("those that wait or never began don't push out one with logs", async () => {
  const living = await thisProcess();
  const dead = { ...living, born: "long ago" };
  const numbers = Array.from({ length: 12 }, (_, index) => 10 + index);
  for (const number of numbers) make(`a${number}`, dead, "phone.log");
  make("a00", living, "phone.log");
  make("a01", null, "phone.log");
  for (const number of numbers) make(`b${number}`, dead);
  for (const number of numbers) make(`c${number}`, living);
  await clearOldRuns(runs);
  assert.deepEqual(readdirSync(runs).sort(), [
    "a00",
    ...numbers.slice(2).map((number) => `a${number}`),
    ...numbers.map((number) => `c${number}`),
  ]);
});
