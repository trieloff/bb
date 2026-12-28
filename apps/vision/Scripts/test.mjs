#!/usr/bin/env node
import { spawn } from "node:child_process";
import {
  createWriteStream,
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  statfsSync,
  writeFileSync,
} from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const APP = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const REPO = path.resolve(APP, "../..");
const BUILD = path.join(APP, "build/test");
const LOGS = path.join(BUILD, "logs");
const SERVER_DATA = path.join(BUILD, `demo-server-${process.pid}`);
const QUEUE = path.join(os.homedir(), "Library/Caches/bb-vision-tests");
const DEVICES = path.join(
  os.homedir(),
  "Library/Developer/CoreSimulator/Devices",
);
const XCODEBUILD = "/usr/bin/xcodebuild";
const XCRUN = "/usr/bin/xcrun";

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const GIGABYTE = 1024 ** 3;
const LARGEST_SIMULATOR = 3 * GIGABYTE;
const LEAST_FREE_SPACE = 50 * GIGABYTE;
const UNIT_TESTS_AT_ONCE = 6;
const TEST_LIMIT = 2 * MINUTE;
const START_LIMIT = 8 * MINUTE;
const START_LIMIT_WITHOUT_PERMISSION = 3 * MINUTE;
const SILENCE_LIMIT = 3 * MINUTE;
const HAS_STARTED = /^(Test Suite .* started|. Test run started)/mu;
const UNIT_TIME = /Test run with \d+ tests .* after ([\d.]+) seconds/u;
const NO_PERMISSION = `No test started within ${START_LIMIT_WITHOUT_PERMISSION / MINUTE} minutes. macOS may be waiting for a password
before Xcode may take control of a process; an approval lasts 10 hours. Run a test
from Xcode to be asked for it, or turn developer mode on for good:
  sudo DevToolsSecurity -enable`;

const APP_TESTS = {
  scheme: "BBVision",
  unitTests: "BBVisionTests",
  screenTests: "BBVisionUITests",
};
const WATCH_TESTS = {
  scheme: "BBVisionWatch",
  unitTests: "BBVisionWatchTests",
  screenTests: "BBVisionWatchUITests",
};
const IOS = { sdk: "iphonesimulator", name: "iOS Simulator", ...APP_TESTS };
const VISIONOS = {
  sdk: "xrsimulator",
  name: "visionOS Simulator",
  ...APP_TESTS,
};
const WATCHOS = {
  sdk: "watchsimulator",
  name: "watchOS Simulator",
  ...WATCH_TESTS,
};
const SIMULATORS = {
  phone: { model: "iPhone 18 Pro", platform: IOS },
  duo: {
    model: "iPhone Duo",
    platform: IOS,
    differs: [
      "SmokeTests/testAddsAProject",
      "SmokeTests/testAnswersByVoiceAndTakesItBack",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAnswersInOnesOwnWords",
      "SmokeTests/testAttachesTheLatestScreenshots",
      "SmokeTests/testFindsAThreadByItsName",
      "SmokeTests/testGivesEachRowTheSameRoom",
      "SmokeTests/testGoesBackToTheListFromAThread",
      "SmokeTests/testHasTheDetailsWhereThereIsRoom",
      "SmokeTests/testKeepsItsRowsWhereTheyWere",
      "SmokeTests/testKeepsTheBarsSignsLegible",
      "SmokeTests/testKeepsTheTalkFromTabToTabAndInASheet",
      "SmokeTests/testNarrowsASearchDownAndWidensItAgain",
      "SmokeTests/testOpensAndClosesTheHeaderOverAThread",
      "SmokeTests/testOpensTheSettingsOfBB",
      "SmokeTests/testReadsAllAndTakesItBack",
      "SmokeTests/testShowsACoordinatorsWater",
      "SmokeTests/testShowsPageMenusAsSystemMenus",
      "SmokeTests/testShowsPicturesSideBySide",
      "SmokeTests/testShowsTheCards",
      "SmokeTests/testShowsThePagesButtonsInTheBar",
      "SmokeTests/testSwipesAThread",
      "SmokeTests/testTicksOffSmallThings",
      "SmokeTests/testWakesAThreadInItsBox",
      "SmokeTests/testWritesInTheAppsMessageBox",
    ],
  },
  pad: {
    model: "iPad Pro 11-inch (M5)",
    platform: IOS,
    differs: [
      "SmokeTests/testActsOnSeveralThreads",
      "SmokeTests/testAddsAProject",
      "SmokeTests/testAddsAThreadOnceTheProjectsAreHidden",
      "SmokeTests/testAllowsACommand",
      "SmokeTests/testAnswersByVoiceAndTakesItBack",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAnswersInOnesOwnWords",
      "SmokeTests/testAnswersSeveralQuestions",
      "SmokeTests/testAsksBeforeItMerges",
      "SmokeTests/testAttachesTheLatestScreenshots",
      "SmokeTests/testChangesTheThreadWhileWriting",
      "SmokeTests/testChangesWhatTheAgentMayDo",
      "SmokeTests/testDismissesAStep",
      "SmokeTests/testDoesACommandFromThePalette",
      "SmokeTests/testEntersAKeyFromTheInbox",
      "SmokeTests/testFindsAThreadInSpiteOfAMistake",
      "SmokeTests/testFindsThingsOfEveryKind",
      "SmokeTests/testGivesTheCursorBackToTheMessage",
      "SmokeTests/testGoesBackAndForwardThroughThreads",
      "SmokeTests/testGoesBackToTheListFromAThread",
      "SmokeTests/testGoesOnToTheNextThread",
      "SmokeTests/testGoesToAThreadStartedFromThisOne",
      "SmokeTests/testGoesToTheFieldWithTheKeyboard",
      "SmokeTests/testHasOneInboxWithAnyServer",
      "SmokeTests/testHasTheDetailsOverTheThreadBesideTheList",
      "SmokeTests/testHasTheDetailsWhereThereIsRoom",
      "SmokeTests/testHasTheThreadsOnTheFlatHalfOnly",
      "SmokeTests/testHidesTheListBesideAThreadOnlyThePageHas",
      "SmokeTests/testIsCalmWhenNothingWaits",
      "SmokeTests/testKeepsTheBarsSignsLegible",
      "SmokeTests/testKeepsTheBoxFromThreadToThread",
      "SmokeTests/testKeepsTheKeyboard",
      "SmokeTests/testKeepsTheMessageBoxInViewBesideTheList",
      "SmokeTests/testKeepsTheTalkFromTabToTabAndInASheet",
      "SmokeTests/testKeepsTheThreadFromTabToTab",
      "SmokeTests/testKeepsTheThreadInItsPlaceBesideTheSidebars",
      "SmokeTests/testLaysTheListOverAnUprightThread",
      "SmokeTests/testMaximizesWhatIsOpen",
      "SmokeTests/testNamesTheSearch",
      "SmokeTests/testOpensAThreadInItsOwnWindowAndReturns",
      "SmokeTests/testOpensAndClosesTabs",
      "SmokeTests/testOpensAndClosesTheHeaderOverAThread",
      "SmokeTests/testOpensTheSettingsOfBB",
      "SmokeTests/testPicksAProject",
      "SmokeTests/testPutsOffOneThing",
      "SmokeTests/testPutsTheCardsInOrder",
      "SmokeTests/testReadsATable",
      "SmokeTests/testReturnsToSmallThings",
      "SmokeTests/testSaysWhatComesBelowAFewSmallThings",
      "SmokeTests/testSearchesForWhatThePaletteDoesNotHave",
      "SmokeTests/testShowsACoordinatorsWater",
      "SmokeTests/testShowsAThreadsFilesAndChanges",
      "SmokeTests/testShowsPicturesSideBySide",
      "SmokeTests/testShowsTheCards",
      "SmokeTests/testShowsThePagesButtonsInTheBar",
      "SmokeTests/testShowsWhatWaitsInTheNextThread",
      "SmokeTests/testSwitchesToTheOtherThreadAndBack",
      "SmokeTests/testTicksOffSmallThings",
      "SmokeTests/testUnfoldsWhatAThreadWaitsFor",
      "SmokeTests/testWakesAThreadInItsBox",
      "SmokeTests/testWritesInTheAppsMessageBox",
      "SmokeTests/testWritesToTheThreadInFront",
    ],
  },
  vision: { model: "Apple Vision Pro", platform: VISIONOS },
  watch: { model: "Apple Watch SE 3 (40mm)", platform: WATCHOS },
  ultra: {
    model: "Apple Watch Ultra 4 (49mm)",
    platform: WATCHOS,
    differs: ["SmokeTests/testShowsEachKindOfCard"],
  },
};

const USAGE = `usage: node Scripts/test.mjs [options] [${Object.keys(SIMULATORS).join("|")} …]

Runs the unit and UI tests, on one simulator after the other. Waits its turn while
another checkout builds or has a simulator running. The iPhone Duo and the iPad run
only the UI tests of what differs on them. watch and ultra are the smallest and the
largest Apple Watch, with an app and tests of their own.

  --all                  every test on every simulator
  --only <Suite[/test]>  only these tests, such as SmokeTests/testStartsANewThread;
                         of the watch app's only if you name watch or ultra
  --no-build             the products of the last build
  --animated             with the system's animations at their own speed
  --clean                deletes this checkout's builds
  --delete-simulators    deletes the simulators, which all checkouts share`;

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    all: { type: "boolean", default: false },
    only: { type: "string", multiple: true, default: [] },
    "no-build": { type: "boolean", default: false },
    animated: { type: "boolean", default: false },
    clean: { type: "boolean", default: false },
    "delete-simulators": { type: "boolean", default: false },
    help: { type: "boolean", default: false },
  },
});

const usual = Object.keys(SIMULATORS).filter(
  (name) => options.only.length === 0 || SIMULATORS[name].platform !== WATCHOS,
);
const chosen = positionals.length > 0 ? positionals : usual;
const unknown = chosen.filter((name) => !(name in SIMULATORS));
if (options.help || unknown.length > 0) {
  console.log(USAGE);
  process.exit(options.help ? 0 : 1);
}

const running = new Set();
let booted = null;
let isPermitted = true;

function start(command, args, { log, ...settings } = {}) {
  const child = spawn(command, args, {
    cwd: APP,
    stdio: ["ignore", "pipe", "pipe"],
    detached: true,
    ...settings,
  });
  running.add(child);
  child.on("close", () => running.delete(child));
  if (log) {
    const file = createWriteStream(path.join(LOGS, log));
    child.stdout.pipe(file, { end: false });
    child.stderr.pipe(file, { end: false });
    child.on("close", () => file.end());
  }
  return child;
}

function stop(child) {
  try {
    process.kill(-child.pid, "SIGTERM");
  } catch (error) {
    if (!["ESRCH", "EPERM"].includes(error.code)) throw error;
  }
}

function run(
  command,
  args,
  { patience = 10 * MINUTE, watch = () => {}, ...settings } = {},
) {
  return new Promise((resolve, reject) => {
    const child = start(command, args, settings);
    const output = [];
    const errors = [];
    child.stdout.on("data", (chunk) => output.push(chunk));
    child.stderr.on("data", (chunk) => errors.push(chunk));
    watch(child);
    const timer = setTimeout(() => stop(child), patience);
    child.on("error", reject);
    child.on("close", (code) => {
      clearTimeout(timer);
      const [text, complaints] = [output, errors].map((chunks) =>
        Buffer.concat(chunks).toString("utf8"),
      );
      resolve({ code, output: text, complaints });
    });
  });
}

async function need(command, args, settings) {
  const { code, output, complaints } = await run(command, args, settings);
  if (code !== 0) {
    const tail = `${output}\n${complaints}`.split("\n").slice(-40).join("\n");
    throw new Error(`${path.basename(command)} ${args[0]} failed\n${tail}`);
  }
  return output;
}

const pause = (time) => new Promise((resolve) => setTimeout(resolve, time));

let waited = 0;
let waiting = null;

function holderOf(note) {
  try {
    const { checkout, since } = JSON.parse(readFileSync(note, "utf8"));
    return `${checkout}, since ${since}`;
  } catch {
    return "another run";
  }
}

async function isHeldAbove(lock) {
  const processes = new Map(
    (await need("/bin/ps", ["-Axo", "pid=,ppid=,command="]))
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

async function queueFor(name) {
  mkdirSync(QUEUE, { recursive: true });
  const note = path.join(QUEUE, `${name}.json`);
  const began = Date.now();
  const lock = spawn(
    "/usr/bin/lockf",
    [
      "-k",
      path.join(QUEUE, `${name}.lock`),
      "/bin/sh",
      "-c",
      "echo held; exec cat",
    ],
    { stdio: ["pipe", "pipe", "inherit"], detached: true },
  );
  waiting = lock;
  const closed = new Promise((resolve) => lock.once("close", resolve));
  let told = "";
  const timer = setInterval(() => {
    const holder = holderOf(note);
    if (holder !== told) console.log(`Waiting for ${holder} (${name})`);
    told = holder;
  }, SECOND);
  try {
    await new Promise((resolve, reject) => {
      lock.stdout.once("data", resolve);
      lock.once("error", reject);
      lock.once("close", () => reject(new Error(`No lock for the ${name}`)));
    });
  } finally {
    clearInterval(timer);
    waiting = null;
  }
  waited += Date.now() - began;
  const since = new Date().toTimeString().slice(0, 5);
  const checkout = REPO.replace(os.homedir(), "~");
  writeFileSync(note, JSON.stringify({ checkout, since, pid: process.pid }));
  return async () => {
    rmSync(note, { force: true });
    lock.stdin.end();
    await closed;
  };
}

async function inTurn(what, work) {
  const name = existsSync(path.join(QUEUE, "one-at-a-time"))
    ? "simulator"
    : what;
  if (await isHeldAbove(`/${name}.lock`)) return work();
  const release = await queueFor(name);
  try {
    return await work();
  } finally {
    await release();
    await pause(SECOND);
  }
}

const simctl = (...args) => need(XCRUN, ["simctl", ...args]);

async function timed(work) {
  const began = Date.now();
  const result = await work();
  return { result, time: Date.now() - began };
}

const simulatorName = ({ model }) => `${model} [bb Vision tests]`;

async function findSimulators() {
  const { devices } = JSON.parse(await simctl("list", "devices", "-j"));
  return Object.values(devices).flat();
}

async function simulatorFor(simulator) {
  const name = simulatorName(simulator);
  const known = (await findSimulators()).find(
    (device) => device.name === name && device.isAvailable,
  );
  return known?.udid ?? (await simctl("create", name, simulator.model)).trim();
}

async function ownSimulators() {
  const names = Object.values(SIMULATORS).map(simulatorName);
  return (await findSimulators()).filter(({ name }) => names.includes(name));
}

async function sizeOf(udid) {
  const { output } = await run("/usr/bin/du", [
    "-sk",
    path.join(DEVICES, udid),
  ]);
  return (Number.parseInt(output, 10) || 0) * 1024;
}

function hasFreeSpace() {
  const { bavail, bsize } = statfsSync(DEVICES);
  return bavail * bsize >= LEAST_FREE_SPACE;
}

async function putAway(udid) {
  await run(XCRUN, ["simctl", "shutdown", udid]);
  if (!hasFreeSpace() || (await sizeOf(udid)) > LARGEST_SIMULATOR)
    await run(XCRUN, ["simctl", "erase", udid]);
}

async function putAwayAll() {
  for (const { udid } of await ownSimulators()) await putAway(udid);
}

function copiesOf(app, installed) {
  const name = app.slice(app.indexOf(".bbvision"));
  return [...installed.matchAll(/^ {4}"([^"]+)" = +\{$/gmu)]
    .map(([, id]) => id)
    .filter((id) => id !== app && id.endsWith(name));
}

async function forgetLastRun(udid, testRun, { unitTests }) {
  const app = await need("/usr/bin/plutil", [
    "-extract",
    `${unitTests}.TestHostBundleIdentifier`,
    "raw",
    testRun,
  ]);
  await simctl("uninstall", udid, app.trim());
  for (const copy of copiesOf(app.trim(), await simctl("listapps", udid)))
    await simctl("uninstall", udid, copy);
  await simctl("keychain", udid, "reset");
}

async function letAppearanceChange(udid) {
  for (const look of ["dark", "light"]) {
    await run(XCRUN, ["simctl", "ui", udid, "appearance", look]);
  }
}

async function stopScreenTime(udid) {
  const domain = `user/${os.userInfo().uid}`;
  const agent = "com.apple.ScreenTimeSettingsAgent";
  const stop = ["launchctl", "bootout", `${domain}/${agent}`];
  await run(XCRUN, ["simctl", "spawn", udid, ...stop], {
    patience: 30 * SECOND,
  });
}

async function deleteSimulators() {
  await putAwayAll();
  for (const { name, udid } of await ownSimulators()) {
    await simctl("delete", udid);
    console.log(`Deleted ${name}`);
  }
}

const productsOf = ({ sdk }) => path.join(BUILD, sdk);

async function build() {
  await need(
    "pnpm",
    [
      "exec",
      "turbo",
      "run",
      "build",
      "--filter=@bb/demo-server",
      "--output-logs=errors-only",
    ],
    { cwd: REPO, log: "demo-server-build.log" },
  );
  await need("xcodegen", ["generate", "--quiet"]);
  const platforms = new Set(chosen.map((name) => SIMULATORS[name].platform));
  for (const platform of platforms) {
    await inTurn("build", () => buildFor(platform));
  }
}

function buildFor(platform) {
  return need(
    XCODEBUILD,
    [
      "-project",
      "BBVision.xcodeproj",
      "-skipPackagePluginValidation",
      "-scheme",
      platform.scheme,
      "-configuration",
      "Debug",
      "-destination",
      `generic/platform=${platform.name}`,
      "-derivedDataPath",
      productsOf(platform),
      "ARCHS=arm64",
      "COMPILER_INDEX_STORE_ENABLE=NO",
      "CODE_SIGN_IDENTITY=-",
      "build-for-testing",
    ],
    { log: `build-${platform.sdk}.log` },
  );
}

async function testRunOf(platform) {
  const folder = path.join(productsOf(platform), "Build/Products");
  const [latest] = readdirSync(folder)
    .filter((name) => name.endsWith(".xctestrun"))
    .map((name) => path.join(folder, name))
    .sort((a, b) => statSync(b).mtimeMs - statSync(a).mtimeMs);
  if (!latest) throw new Error("There's nothing built yet.");
  await need("/usr/bin/plutil", [
    "-replace",
    `${platform.unitTests}.InProcessParallelizationEnabled`,
    "-bool",
    "YES",
    latest,
  ]);
  return latest;
}

function freePort() {
  return new Promise((resolve, reject) => {
    const probe = net.createServer();
    probe.on("error", reject);
    probe.listen(0, "127.0.0.1", () => {
      const { port } = probe.address();
      probe.close(() => resolve(port));
    });
  });
}

async function answers(url) {
  const end = Date.now() + MINUTE;
  while (Date.now() < end) {
    const response = await fetch(url).catch(() => null);
    if (response?.ok) return;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  throw new Error(`${url} doesn't answer; see ${LOGS}`);
}

async function startServers() {
  const demo = await freePort();
  start(
    "pnpm",
    [
      "exec",
      "wrangler",
      "dev",
      "--local",
      "--persist-to",
      SERVER_DATA,
      "--port",
      String(demo),
    ],
    {
      cwd: path.join(REPO, "apps/demo-server"),
      log: "demo-server.log",
    },
  );
  await answers(`http://127.0.0.1:${demo}/health`);
  const port = await freePort();
  start(
    process.execPath,
    ["UITests/stand-in-server.mjs", String(port), String(demo)],
    { log: "stand-in-server.log" },
  );
  await answers(`http://127.0.0.1:${port}/health`);
  return port;
}

function bundleOf(only, { unitTests, screenTests }) {
  const isScreenTest = only.startsWith("SmokeTests");
  return `${isScreenTest ? screenTests : unitTests}/${only}`;
}

function testsFor({ differs = [] }) {
  if (options.only.length > 0) return options.only;
  return options.all ? [] : differs;
}

function missingFrom(cases, { differs = [] }) {
  if (options.only.length > 0 || options.all) return [];
  const names = new Set(cases.map((test) => test.name.replace(/\(.*$/u, "")));
  return differs
    .map((test) => test.split("/")[1])
    .filter((test) => !names.has(test));
}

function* testCases(nodes, bundle) {
  for (const node of nodes) {
    if (node.nodeType === "Test Case") yield { ...node, bundle };
    else
      yield* testCases(
        node.children ?? [],
        /bundle$/iu.test(node.nodeType) ? node.name : bundle,
      );
  }
}

function* messages(node) {
  for (const child of node.children ?? []) {
    if (child.nodeType === "Failure Message") yield child.name.split("\n")[0];
    else yield* messages(child);
  }
}

async function readResults(bundle) {
  const { code, output } = await run(XCRUN, [
    "xcresulttool",
    "get",
    "test-results",
    "tests",
    "--path",
    bundle,
  ]);
  return code === 0 ? [...testCases(JSON.parse(output).testNodes)] : [];
}

class NoTestStarted extends Error {}

function watchTests(state) {
  return (child) => {
    let latest = Date.now();
    const began = latest;
    let output = "";
    child.stdout.on("data", (chunk) => {
      latest = Date.now();
      if (state.hasStarted) return;
      output += chunk;
      state.hasStarted = HAS_STARTED.test(output);
    });
    const timer = setInterval(() => {
      const startLimit = isPermitted
        ? START_LIMIT
        : START_LIMIT_WITHOUT_PERMISSION;
      const limit = state.hasStarted ? SILENCE_LIMIT : startLimit;
      const since = state.hasStarted ? latest : began;
      if (Date.now() - since > limit) stop(child);
    }, SECOND);
    child.on("close", () => clearInterval(timer));
  };
}

async function test(name, port) {
  const { model, platform } = SIMULATORS[name];
  await putAwayAll();
  const udid = await simulatorFor(SIMULATORS[name]);
  const results = path.join(BUILD, `${name}.xcresult`);
  rmSync(results, { recursive: true, force: true });
  const testRun = await testRunOf(platform);
  const state = { hasStarted: false };
  booted = udid;
  try {
    const boot = await timed(() =>
      need(XCRUN, ["simctl", "bootstatus", udid, "-b"], {
        patience: 3 * MINUTE,
      }),
    );
    await letAppearanceChange(udid);
    await stopScreenTime(udid);
    await forgetLastRun(udid, testRun, platform);
    const tests = await timed(() =>
      run(
        XCODEBUILD,
        [
          "-xctestrun",
          testRun,
          "-destination",
          `platform=${platform.name},id=${udid}`,
          "-derivedDataPath",
          productsOf(platform),
          "-resultBundlePath",
          results,
          "-collect-test-diagnostics",
          "never",
          "-test-timeouts-enabled",
          "YES",
          "-default-test-execution-time-allowance",
          String(TEST_LIMIT / SECOND),
          "-maximum-test-execution-time-allowance",
          String(TEST_LIMIT / SECOND),
          ...testsFor(SIMULATORS[name]).map(
            (only) => `-only-testing:${bundleOf(only, platform)}`,
          ),
          "test-without-building",
        ],
        {
          log: `${name}.log`,
          patience: 30 * MINUTE,
          watch: watchTests(state),
          env: {
            ...process.env,
            TEST_RUNNER_BB_SERVER: `http://127.0.0.1:${port}`,
            TEST_RUNNER_BB_CONNECT: `http://localhost:${port}`,
            TEST_RUNNER_BB_ANIMATED: options.animated ? "1" : "0",
            TEST_RUNNER_SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:
              String(UNIT_TESTS_AT_ONCE),
          },
        },
      ),
    );
    if (!state.hasStarted && !isPermitted)
      throw new NoTestStarted(NO_PERMISSION);
    const cases = await readResults(results);
    return {
      model,
      cases,
      missing: missingFrom(cases, SIMULATORS[name]),
      hasStarted: state.hasStarted,
      hasFinished: tests.result.code === 0,
      boot: boot.time,
      unit: Number(UNIT_TIME.exec(tests.result.output)?.[1] ?? 0) * SECOND,
    };
  } finally {
    await putAway(udid);
    booted = null;
  }
}

const COLUMNS = [24, 8, 8, 9, 8, 8, 8, 8];
const line = (cells) =>
  cells
    .map((cell, index) =>
      index === 0
        ? cell.padEnd(COLUMNS[index])
        : String(cell).padStart(COLUMNS[index]),
    )
    .join("");
const clock = (time) => {
  const seconds = Math.round(time / SECOND);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, "0")}`;
};

function summarize(outcome) {
  const { model, cases, missing, hasStarted, hasFinished } = outcome;
  const { boot, unit, total } = outcome;
  const count = (result) =>
    cases.filter((test) => test.result === result).length;
  const onScreen = cases
    .filter((test) => /UITests$/u.test(test.bundle))
    .reduce((sum, test) => sum + (test.durationInSeconds ?? 0) * SECOND, 0);
  const failed = cases.filter((test) => test.result === "Failed");
  const isWhole = hasFinished && cases.length > 0;
  const isSound = isWhole && failed.length === 0 && missing.length === 0;
  const details = [
    ...failed.flatMap((test) => [
      `  ✘ ${test.name}`,
      ...[...messages(test)].map((message) => `      ${message}`),
    ]),
    ...missing.map((test) => `  ✘ ${test} didn't run`),
    ...(isWhole || failed.length > 0
      ? []
      : [`  ✘ ${hasStarted ? "The run broke off" : "No test started"}`]),
  ];
  return {
    isSound,
    details,
    row: line([
      model,
      count("Passed"),
      count("Failed"),
      count("Skipped"),
      clock(boot),
      clock(unit),
      clock(onScreen),
      clock(total),
    ]),
  };
}

function stopAll() {
  for (const child of running) stop(child);
}

process.on("exit", () => {
  rmSync(SERVER_DATA, { recursive: true, force: true, maxRetries: 3 });
});

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, async () => {
    stopAll();
    if (waiting) stop(waiting);
    if (booted) await run(XCRUN, ["simctl", "shutdown", booted]);
    process.exit(1);
  });
}

if (options.clean || options["delete-simulators"]) {
  if (options["delete-simulators"]) await inTurn("simulator", deleteSimulators);
  if (options.clean) rmSync(BUILD, { recursive: true, force: true });
  process.exit(0);
}

const { output: security } = await run("/usr/sbin/DevToolsSecurity", [
  "-status",
]);
isPermitted = !security.includes("disabled");
if (!isPermitted)
  console.log(
    "Developer mode is off, so tests only start while an approval by password lasts.",
  );

mkdirSync(LOGS, { recursive: true });
if (!options["no-build"]) {
  const { time } = await timed(build);
  console.log(`Built in ${clock(time - waited)}.`);
}

const began = Date.now();
waited = 0;
const summaries = [];
try {
  const port = await startServers();
  console.log(
    line(["", "passed", "failed", "skipped", "start", "unit", "UI", "total"]),
  );
  for (const name of chosen) {
    const { result, time } = await inTurn("simulator", () =>
      timed(() => test(name, port)),
    );
    const summary = summarize({ ...result, total: time });
    summaries.push(summary);
    console.log([summary.row, ...summary.details].join("\n"));
  }
} catch (error) {
  if (!(error instanceof NoTestStarted)) throw error;
  console.error(`\n${error.message}`);
  process.exitCode = 1;
} finally {
  stopAll();
}
if (process.exitCode) process.exit();

const isSound = summaries.every((summary) => summary.isSound);
console.log(
  `\n${isSound ? "All passed" : "Some failed"} in ${clock(Date.now() - began - waited)}, after waiting ${clock(waited)}. Logs: ${path.relative(process.cwd(), LOGS)}`,
);
process.exit(isSound ? 0 : 1);
