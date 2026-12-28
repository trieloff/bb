import assert from "node:assert/strict";
import { test } from "node:test";
import { TIMES, overdue, twiceIfNeeded } from "./attempts.mjs";

const passed = { hasStarted: true, hasFinished: true };
const failed = { hasStarted: true, hasFinished: false };
const never = { hasStarted: false, hasFinished: false };

async function tried(outcomes, mayRetry) {
  const suffixes = [];
  const said = [];
  const attempt = async (suffix) => {
    suffixes.push(suffix);
    const outcome = outcomes[suffixes.length - 1];
    if (outcome instanceof Error) throw outcome;
    return outcome;
  };
  const tell = (words) => said.push(words);
  const work = twiceIfNeeded(attempt, { mayRetry, tell });
  const outcome = await work.catch((error) => error);
  return { outcome, suffixes, said };
}

test("tries once more if no test started or the install failed", async () => {
  const silent = await tried([never, passed]);
  assert.deepEqual(silent.suffixes, ["", "-again"]);
  assert.equal(silent.outcome, passed);
  const broken = await tried([new Error("install failed\nlog"), failed]);
  assert.equal(broken.outcome, failed);
  assert.deepEqual(broken.said, ["  install failed. Trying once more."]);
});

test("tries no third time, and never after a test ran", async () => {
  const twice = await tried([never, never, passed]);
  assert.deepEqual([twice.suffixes.length, twice.outcome], [2, never]);
  const error = new Error("again");
  assert.equal((await tried([never, error])).outcome, error);
  assert.equal((await tried([failed, passed])).outcome, failed);
});

test("doesn't try again when it can't help", async () => {
  const error = new Error("needs a password");
  const { outcome, suffixes } = await tried([error, passed], () => false);
  assert.deepEqual([outcome, suffixes.length], [error, 1]);
});

test("counts the 30 minutes from the first test", () => {
  const began = 0;
  const firstTest = TIMES.start - 1;
  const run = { began, firstTest, isPermitted: true };
  const end = firstTest + TIMES.tests;
  assert.equal(overdue({ ...run, latest: end }, end), null);
  assert.equal(overdue({ ...run, latest: end }, end + 1), "tests");
  const quiet = firstTest + TIMES.silence + 1;
  assert.equal(overdue({ ...run, latest: firstTest }, quiet), "silence");
  assert.equal(overdue({ began, isPermitted: true }, TIMES.start), null);
  assert.equal(overdue({ began, isPermitted: true }, TIMES.start + 1), "start");
  assert.equal(overdue({ began, isPermitted: false }, TIMES.start), "start");
});
