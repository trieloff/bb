#!/usr/bin/env node
import { execFile, spawn } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
  statfsSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";

export const CACHE =
  process.env.BB_VISION_CACHE ??
  path.join(os.homedir(), "Library/Caches/bb-vision-tests");
const TICKETS = path.join(CACHE, "queue");
const LOCK = path.join(CACHE, "simulator.lock");
const CHECKS = path.join(CACHE, "checks");
const CHECK_LOCKS = ["check.lock", "check-2.lock"].map((name) =>
  path.join(CACHE, name),
);
const NOTE = path.join(CACHE, "simulator.json");
const IS_LOCKED = 75;
const IN_TURN = "BB_VISION_TURN";

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const GIGABYTE = 1024 ** 3;
export const LIMITS = {
  idle: 0.3,
  free: 45 * GIGABYTE,
  leastFree: 40 * GIGABYTE,
  patience: 10 * MINUTE,
  look: 2 * SECOND,
};

const execute = promisify(execFile);
const pause = (time) => new Promise((resolve) => setTimeout(resolve, time));
const clock = (time) => new Date(time).toTimeString().slice(0, 5);
const checkoutOf = (folder) => folder.replace(os.homedir(), "~");

export function writeWhole(file, value) {
  const draft = path.join(
    path.dirname(file),
    `.${path.basename(file)}-${process.pid}`,
  );
  writeFileSync(draft, JSON.stringify(value));
  renameSync(draft, file);
}

export function readNote(file) {
  try {
    return JSON.parse(readFileSync(file, "utf8"));
  } catch {
    return null;
  }
}

async function birthsOf(pids) {
  const { stdout } = await execute(
    "/bin/ps",
    ["-o", "pid=,stat=,lstart=", "-p", [process.pid, ...pids].join(",")],
    { env: { LC_ALL: "C", TZ: "UTC" } },
  );
  return new Map(
    stdout
      .split("\n")
      .map((row) => /^\s*(\d+)\s+(\S+)\s+(.+?)\s*$/u.exec(row))
      .filter((row) => row && !row[2].startsWith("Z"))
      .map(([, pid, , born]) => [Number(pid), born]),
  );
}

let myself = null;
export async function thisProcess() {
  myself ??= {
    pid: process.pid,
    born: (await birthsOf([])).get(process.pid),
  };
  return myself;
}

export async function livingOf(marks) {
  if (marks.length === 0) return [];
  const births = await birthsOf(marks.map(({ pid }) => pid));
  return marks.filter(({ pid, born }) => births.get(pid) === born);
}

async function ticketsInLine(folder = TICKETS) {
  if (!existsSync(folder)) return [];
  const tickets = readdirSync(folder)
    .filter((name) => name.endsWith(".json") && !name.startsWith("."))
    .sort()
    .map((name) => ({ ...readNote(path.join(folder, name)), name }))
    .filter(({ pid }) => pid);
  const living = new Set(await livingOf(tickets).catch(() => tickets));
  for (const ticket of tickets)
    if (!living.has(ticket))
      rmSync(path.join(folder, ticket.name), { force: true });
  return tickets.filter((ticket) => living.has(ticket));
}

async function outsider() {
  const note = readNote(NOTE);
  const births = await birthsOf(note ? [note.pid] : []);
  return births.has(note?.pid)
    ? `${note.checkout}, since ${note.since}`
    : "a run outside the queue";
}

function isTaken() {
  return execute("/usr/bin/lockf", ["-knst", "0", LOCK, "/usr/bin/true"]).then(
    () => false,
    ({ code }) => code === IS_LOCKED,
  );
}

function named({ checkout, what, asked, began, lack }) {
  if (began) return `${checkout} (${what}, since ${clock(began)})`;
  const reason = lack ? `for ${lack}` : `since ${clock(asked)}`;
  return `${checkout} (${what}, waits ${reason})`;
}

export async function whoIsThere() {
  const tickets = await ticketsInLine();
  const holder = tickets.find(({ began, lack }) => began || lack);
  const waiting = tickets.filter((ticket) => ticket !== holder);
  const other = !holder && (await isTaken()) ? await outsider() : "nobody";
  return [
    `Has it: ${holder ? named(holder) : other}`,
    ...(waiting.length > 0
      ? [`Waiting: ${waiting.map(named).join(", ")}`]
      : []),
  ].join("\n");
}

const gigabytes = (size) => Math.floor(size / GIGABYTE);
const percent = (share) => Math.floor(share * 100);

export function obstacle({ idle, free }, atFront, limits = LIMITS) {
  const isPatient = atFront < limits.patience;
  const needed = isPatient ? limits.free : limits.leastFree;
  if (free < needed)
    return `${gigabytes(needed)} GB of free disk, there are ${gigabytes(free)}`;
  if (isPatient && idle < limits.idle)
    return `${percent(limits.idle)} % idle CPU, there is ${percent(idle)} %`;
  return null;
}

function processorTime() {
  const times = os.cpus().map(({ times }) => times);
  const idle = times.reduce((sum, time) => sum + time.idle, 0);
  const all = times
    .flatMap((time) => Object.values(time))
    .reduce((sum, time) => sum + time, 0);
  return { idle, all };
}

export async function measureMac() {
  const before = processorTime();
  await pause(5 * SECOND);
  const after = processorTime();
  const { bavail, bsize } = statfsSync(CACHE);
  return {
    idle: (after.idle - before.idle) / (after.all - before.all),
    free: bavail * bsize,
  };
}

const held = new Set();
const mine = new Set();

function letGo(lock) {
  held.delete(lock);
  try {
    process.kill(-lock.pid, "SIGTERM");
  } catch (error) {
    if (!["ESRCH", "EPERM"].includes(error.code)) throw error;
  }
}

process.on("exit", () => {
  for (const lock of held) letGo(lock);
  for (const file of mine) rmSync(file, { force: true });
});

async function takeLock(file = LOCK, isPatient = true) {
  mkdirSync(CACHE, { recursive: true });
  const lock = spawn(
    "/usr/bin/lockf",
    [
      ...["-ks", ...(isPatient ? [] : ["-t", "0"]), file],
      ...["/bin/sh", "-c", "echo held; exec cat"],
    ],
    { stdio: ["pipe", "pipe", "inherit"], detached: true },
  );
  held.add(lock);
  const closed = new Promise((resolve) => lock.once("close", resolve));
  void closed.then(() => held.delete(lock));
  const isHeld = await new Promise((resolve, reject) => {
    lock.stdout.once("data", () => resolve(true));
    lock.once("error", reject);
    lock.once("close", (code) =>
      !isPatient && code === IS_LOCKED
        ? resolve(false)
        : reject(new Error(`No lock for ${file}`)),
    );
  });
  if (!isHeld) return null;
  return async () => {
    lock.stdin.end();
    await closed;
  };
}

async function takeAnyLock(files) {
  for (const file of files) {
    const unlock = await takeLock(file, false);
    if (unlock) return unlock;
  }
  return null;
}

export async function isHeldAbove(lock = "/simulator.lock") {
  const { stdout } = await execute("/bin/ps", ["-Axo", "pid=,ppid=,command="], {
    maxBuffer: 64 * 1024 ** 2,
  });
  const processes = new Map(
    stdout
      .split("\n")
      .map((row) => /^\s*(\d+)\s+(\d+)\s+(.*)$/u.exec(row) ?? [])
      .map(([, pid, parent, command]) => [pid, { parent, command }]),
  );
  let next = processes.get(String(process.ppid));
  while (next) {
    if (/^\S*lockf\s/u.test(next.command) && next.command.includes(lock))
      return true;
    next = processes.get(next.parent);
  }
  return false;
}

async function standInLine(folder, about) {
  mkdirSync(folder, { recursive: true });
  const asked = Date.now();
  const name = `${String(asked).padStart(15, "0")}-${String(process.pid).padStart(7, "0")}.json`;
  const file = path.join(folder, name);
  const ticket = { ...(await thisProcess()), ...about, asked };
  mine.add(file);
  writeWhole(file, ticket);
  return {
    ...{ file, ticket },
    ahead: async () =>
      (await ticketsInLine(folder)).filter((other) => other.name < name),
    leave: () => {
      rmSync(file, { force: true });
      mine.delete(file);
    },
  };
}

function onChange(tell) {
  let told = "";
  return (words) => {
    if (words !== told) tell(words);
    told = words;
  };
}

const howMany = (count) =>
  count === 1 ? "1 check is ahead" : `${count} checks are ahead`;

export async function takeCheckTurn({
  look = LIMITS.look,
  tell = console.log,
} = {}) {
  const line = await standInLine(CHECKS, {});
  const say = onChange(tell);
  try {
    while (true) {
      const ahead = await line.ahead();
      const isNext = ahead.every(({ began }) => began);
      const unlock = isNext && (await takeAnyLock(CHECK_LOCKS));
      if (unlock) {
        writeWhole(line.file, { ...line.ticket, began: Date.now() });
        return async () => {
          line.leave();
          await unlock();
        };
      }
      const count = Math.max(ahead.length, 1);
      say(`Waiting: ${howMany(count)}, and ${CHECK_LOCKS.length} run at once`);
      await pause(look);
    }
  } catch (error) {
    line.leave();
    throw error;
  }
}

export async function takeTurn(
  what,
  {
    checkout = process.cwd(),
    limits = LIMITS,
    measure = measureMac,
    tell = console.log,
  } = {},
) {
  mkdirSync(CACHE, { recursive: true });
  writeFileSync(path.join(CACHE, "one-at-a-time"), "");
  const about = { checkout: checkoutOf(checkout), what };
  const line = await standInLine(TICKETS, about);
  const { file, ticket } = line;
  const say = onChange(tell);
  let release = async () => {};
  const leave = async () => {
    line.leave();
    await release();
  };
  try {
    while (true) {
      const ahead = await line.ahead();
      if (ahead.length === 0) break;
      say(`Waiting for ${ahead.map(named).join(", then ")}`);
      await pause(limits.look);
    }
    const front = Date.now();
    let isFree = false;
    const looking = setInterval(async () => {
      const other = await outsider().catch(() => null);
      if (other && !isFree) say(`First in line, waiting for ${other}`);
    }, limits.look);
    const unlock = await takeLock().finally(() => {
      isFree = true;
      clearInterval(looking);
    });
    release = async () => {
      rmSync(NOTE, { force: true });
      mine.delete(NOTE);
      await unlock();
    };
    writeWhole(file, { ...ticket, lack: "a quiet Mac" });
    while (true) {
      const lack = obstacle(await measure(), Date.now() - front, limits);
      if (!lack) break;
      writeWhole(file, { ...ticket, lack });
      say(`First in line, waiting for ${lack}`);
      await pause(limits.look);
    }
    const began = Date.now();
    writeWhole(file, { ...ticket, began });
    mine.add(NOTE);
    writeWhole(NOTE, {
      checkout: `${ticket.checkout} (${what})`,
      since: clock(began),
      pid: process.pid,
    });
  } catch (error) {
    await leave();
    throw error;
  }
  return { leave, ticket: file, waited: Date.now() - ticket.asked };
}

export async function inTurn(what, work, settings) {
  if (process.env.CI) return work({ waited: 0 });
  if (existsSync(process.env[IN_TURN] ?? "") || (await isHeldAbove()))
    return work({ waited: 0 });
  const turn = await takeTurn(what, settings);
  try {
    return await work(turn);
  } finally {
    await turn.leave();
    await pause(SECOND);
  }
}

function runInTurn([command, ...args]) {
  return inTurn(path.basename(command), async ({ ticket = "" }) => {
    const child = spawn(command, args, {
      stdio: "inherit",
      env: { ...process.env, ...(ticket && { [IN_TURN]: ticket }) },
    });
    const pass = (signal) => child.kill(signal);
    process.removeAllListeners("SIGINT").removeAllListeners("SIGTERM");
    process.on("SIGINT", pass).on("SIGTERM", pass);
    return new Promise((resolve, reject) => {
      child.on("error", reject);
      child.on("close", (code) => resolve(code ?? 1));
    });
  });
}

if (process.argv[1] && realpathSync(process.argv[1]) === import.meta.filename) {
  const command = process.argv.slice(2);
  for (const signal of ["SIGINT", "SIGTERM"])
    process.on(signal, () => process.exit(1));
  if (command.length === 0) console.log(await whoIsThere());
  else process.exitCode = await runInTurn(command);
}
