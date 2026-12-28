import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { after, afterEach, test } from "node:test";
import { setTimeout as pause } from "node:timers/promises";

const cache = mkdtempSync(path.join(os.tmpdir(), "bb-vision-queue-"));
process.env.BB_VISION_CACHE = cache;
delete process.env.BB_VISION_TURN;
delete process.env.CI;
const {
  LIMITS,
  inTurn,
  livingOf,
  obstacle,
  takeTurn,
  thisProcess,
  whoIsThere,
} = await import("./queue.mjs");
const tickets = path.join(cache, "queue");
const lock = path.join(cache, "simulator.lock");
const quick = { ...LIMITS, look: 20 };
const quiet = async () => ({ idle: 1, free: LIMITS.free });
const calm = { limits: quick, measure: quiet, tell: () => {} };
const children = new Set();

afterEach(() => {
  for (const child of children) child.kill("SIGKILL");
  children.clear();
});
after(() => rmSync(cache, { recursive: true, force: true }));

function another(what) {
  const code = `
    const { LIMITS, takeTurn } = await import(${JSON.stringify(path.join(import.meta.dirname, "queue.mjs"))});
    const turn = await takeTurn(${JSON.stringify(what)}, {
      checkout: "/trees/${what}",
      limits: { ...LIMITS, look: 20 },
      measure: async () => ({ idle: 1, free: LIMITS.free }),
      tell: (words) => console.log(words),
    });
    console.log("began");
    process.stdin.resume();
    process.stdin.once("end", async () => { await turn.leave(); process.exit(); });`;
  const child = spawn(
    process.execPath,
    ["--input-type=module", "--eval", code],
    { stdio: ["pipe", "pipe", "inherit"] },
  );
  children.add(child);
  child.said = "";
  child.stdout.on("data", (chunk) => (child.said += chunk));
  return child;
}

async function until(isSo) {
  const end = Date.now() + 20_000;
  while (!(await isSo())) {
    assert.ok(Date.now() < end, `Never happened: ${isSo}`);
    await pause(20);
  }
}

const inLine = (count) => () =>
  existsSync(tickets) &&
  readdirSync(tickets).filter((name) => !name.startsWith(".")).length === count;

test("serves in the order they came and says who is ahead", async () => {
  const first = another("first");
  await until(() => first.said.includes("began"));
  const second = another("second");
  await until(inLine(2));
  const third = another("third");
  await until(() => third.said.includes("second"));
  assert.match(
    third.said,
    /Waiting for \/trees\/first \(first, since \d\d:\d\d\), then \/trees\/second \(second, waits since \d\d:\d\d\)/u,
  );
  assert.match(
    await whoIsThere(),
    /Has it: \/trees\/first .*\nWaiting: \/trees\/second .*, \/trees\/third /u,
  );
  first.stdin.end();
  await until(() => second.said.includes("began"));
  assert.ok(!third.said.includes("began"));
  second.stdin.end();
  await until(() => third.said.includes("began"));
  third.stdin.end();
  await once(third, "close");
  assert.ok(inLine(0)());
});

test("goes on after one that was killed, at work or in line", async () => {
  const first = another("first");
  await until(() => first.said.includes("began"));
  const second = another("second");
  await until(inLine(2));
  const third = another("third");
  await until(() => third.said.includes("second"));
  second.kill("SIGKILL");
  first.kill("SIGKILL");
  await until(() => third.said.includes("began"));
  third.stdin.end();
  await once(third, "close");
});

test("is not held up by another process with a dead one's number", async () => {
  mkdirSync(tickets, { recursive: true });
  const { pid } = await thisProcess();
  const stale = path.join(tickets, "000000000000001-0000001.json");
  writeFileSync(stale, JSON.stringify({ pid, born: "long ago", asked: 1 }));
  const turn = await takeTurn("test", calm);
  assert.ok(!existsSync(stale));
  await turn.leave();
});

test("takes one for dead that nobody has buried", async () => {
  const parent = spawn("/bin/sh", ["-c", "sleep 0.5 & echo $!; exec sleep 20"]);
  children.add(parent);
  const [chunk] = await once(parent.stdout, "data");
  const pid = Number(chunk);
  const { stdout } = spawn("/bin/ps", ["-o", "lstart=", "-p", String(pid)], {
    env: { LC_ALL: "C", TZ: "UTC" },
  });
  const born = String((await once(stdout, "data"))[0]).trim();
  assert.equal((await livingOf([{ pid, born }])).length, 1);
  await until(async () => (await livingOf([{ pid, born }])).length === 0);
  process.kill(pid, 0);
});

test("waits for a run of an older branch", async () => {
  const older = spawn("/usr/bin/lockf", [
    ...["-k", lock, "/bin/sh", "-c", "echo held; exec cat"],
  ]);
  children.add(older);
  await once(older.stdout, "data");
  let hasBegun = false;
  const said = [];
  const waiting = takeTurn("test", {
    ...calm,
    tell: (words) => said.push(words),
  }).then((turn) => {
    hasBegun = true;
    return turn;
  });
  await until(() => said.length > 0);
  assert.deepEqual(said, [
    "First in line, waiting for a run outside the queue",
  ]);
  assert.match(await whoIsThere(), /Has it: a run outside the queue/u);
  const note = path.join(cache, "simulator.json");
  for (const checkout of ["~/cart", "~/till"]) {
    writeFileSync(
      note,
      JSON.stringify({ checkout, since: "09:41", pid: process.pid }),
    );
    const words = `First in line, waiting for ${checkout}, since 09:41`;
    await until(() => said.at(-1) === words);
  }
  assert.ok(!hasBegun);
  rmSync(note);
  older.stdin.end();
  await (await waiting).leave();
});

test("waits at the front until the Mac has room", async () => {
  const said = [];
  const seen = [];
  const measured = [
    { idle: 0.1, free: LIMITS.free },
    { idle: 0.9, free: LIMITS.leastFree },
    { idle: 0.9, free: LIMITS.free },
  ];
  const turn = await takeTurn("test", {
    limits: quick,
    measure: async () => {
      seen.push(await whoIsThere());
      return measured.shift();
    },
    tell: (words) => said.push(words),
  });
  await turn.leave();
  const reasons = [
    "a quiet Mac",
    "30 % idle CPU, there is 10 %",
    "45 GB of free disk, there are 40",
  ];
  assert.equal(seen.length, reasons.length);
  for (const [index, reason] of reasons.entries()) {
    assert.match(seen[index], /^Has it: [^\n]*$/u);
    assert.ok(seen[index].endsWith(`(test, waits for ${reason})`), seen[index]);
  }
  const ofRoom = said.filter((words) => !words.includes("outside the queue"));
  assert.deepEqual(ofRoom, [
    "First in line, waiting for 30 % idle CPU, there is 10 %",
    "First in line, waiting for 45 GB of free disk, there are 40",
  ]);
});

test("starts on a busy Mac after ten minutes, but never on a full disk", () => {
  const busy = { idle: 0, free: LIMITS.leastFree };
  assert.match(obstacle(busy, LIMITS.patience - 1), /45 GB/u);
  assert.equal(obstacle(busy, LIMITS.patience), null);
  const full = { idle: 1, free: LIMITS.leastFree - 1 };
  assert.match(obstacle(full, 100 * LIMITS.patience), /40 GB/u);
});

test("has no line in CI, where each run has a Mac to itself", async () => {
  const turn = await takeTurn("test", calm);
  process.env.CI = "true";
  try {
    assert.equal(await inTurn("test", ({ waited }) => waited, calm), 0);
  } finally {
    delete process.env.CI;
    await turn.leave();
  }
});
