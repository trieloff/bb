#!/usr/bin/env node
import { spawn } from "node:child_process";
import {
  createWriteStream,
  existsSync,
  mkdirSync,
  readdirSync,
  rmSync,
  statSync,
  statfsSync,
  symlinkSync,
} from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import { parseArgs } from "node:util";
import { TIMES, overdue, twiceIfNeeded } from "./attempts.mjs";
import {
  buildOf,
  dayAndTime,
  findBuild,
  holdOn,
  keepBuild,
  keepModules,
  latestOf,
  productsIn,
  stateOf,
  versionsFor,
} from "./builds.mjs";
import { homeOf, withPnpm } from "./packages.mjs";
import { readPart, screenTestsIn, selectionOf } from "./parts.mjs";
import { CACHE, inTurn } from "./queue.mjs";
import {
  failedOnScreen,
  followTests,
  hasLostRunner,
  joined,
  restOf,
  retried,
  withLogged,
} from "./results.mjs";
import { noteRun } from "./runs.mjs";

const APP = path.dirname(import.meta.dirname);
const REPO = path.resolve(APP, "../..");
const CHECKOUT = REPO.replace(os.homedir(), "~");
const BUILD = path.join(APP, "build/test");
const RUN = path.join(
  BUILD,
  "runs",
  `${new Date().toLocaleString("sv").replace(/\D/gu, "-")}-${process.pid}`,
);
const SERVER_DATA = path.join(RUN, "demo-server");
const DERIVED = path.join(RUN, "derived");
const WORK = path.join(CACHE, "work");
const WORK_APP = path.join(WORK, "apps/vision");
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
const IN_CI = Boolean(process.env.CI);
const LEAST_FREE_SPACE = 50 * GIGABYTE;
const UNIT_TESTS_AT_ONCE = 6;
const TEST_LIMIT = (IN_CI ? 6 : 2) * MINUTE;
const HAS_STARTED = /^(Test Suite .* started|. Test run started)/mu;
const UNIT_TIME = /Test run with \d+ tests .* after ([\d.]+) seconds/u;
const NO_PERMISSION = `No test started within ${TIMES.startWithoutPermission / MINUTE} minutes. macOS may be waiting for a password
before Xcode may take control of a process; an approval lasts 10 hours. Run a test
from Xcode to be asked for it, or turn developer mode on for good:
  sudo DevToolsSecurity -enable`;

const APP_TESTS = {
  scheme: "BBVision",
  unitTests: "BBVisionTests",
  screenTests: "BBVisionUITests",
  screens: "UITests",
};
const WATCH_TESTS = {
  scheme: "BBVisionWatch",
  unitTests: "BBVisionWatchTests",
  screenTests: "BBVisionWatchUITests",
  screens: "Watch/UITests",
};
const IOS = {
  sdk: "iphonesimulator",
  name: "iOS Simulator",
  modules: "ios",
  ...APP_TESTS,
};
const VISIONOS = {
  sdk: "xrsimulator",
  name: "visionOS Simulator",
  modules: "vision",
  ...APP_TESTS,
};
const WATCHOS = {
  sdk: "watchsimulator",
  name: "watchOS Simulator",
  ...WATCH_TESTS,
};
const MACOS = {
  sdk: "macosx",
  name: "macOS,variant=Mac Catalyst",
  modules: "mac",
  products: "Debug-maccatalyst",
  scheme: "BBVision",
};
const SIMULATORS = {
  phone: {
    model: "iPhone 18 Pro",
    platform: IOS,
    brief: [
      "SmokeTests/testAnswersAnAgent",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAuditsTheDetails",
      "SmokeTests/testAuditsWork",
      "SmokeTests/testFindsAThreadByItsName",
      "SmokeTests/testGoesBackToTheListFromAThread",
      "SmokeTests/testKeepsItsRowsWhereTheyWere",
      "SmokeTests/testListsAllThreadsByDay",
      "SmokeTests/testListsTheProjectsWithoutACoordinator",
      "SmokeTests/testStartsANewThread",
      "SmokeTests/testWritesInTheAppsMessageBox",
    ],
  },
  duo: {
    model: "iPhone Duo",
    platform: IOS,
    differs: [
      "SmokeTests/testAnswersByVoiceAndTakesItBack",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAnswersInOnesOwnWords",
      "SmokeTests/testAnswersSeveralQuestions",
      "SmokeTests/testAttachesTheLatestScreenshots",
      "SmokeTests/testFindsAThreadByItsName",
      "SmokeTests/testGoesBackToTheListFromAThread",
      "SmokeTests/testHasTheDetailsWhereThereIsRoom",
      "SmokeTests/testKeepsItsRowsWhereTheyWere",
      "SmokeTests/testKeepsTheBarsSignsLegible",
      "SmokeTests/testKeepsTheTalkFromTabToTabAndInASheet",
      "SmokeTests/testNamesTheSearch",
      "SmokeTests/testOpensAndClosesTheHeaderOverAThread",
      "SmokeTests/testShowsACoordinatorsWater",
      "SmokeTests/testShowsPageMenusAsSystemMenus",
      "SmokeTests/testShowsThePagesButtonsInTheBar",
      "SmokeTests/testShowsWhatAQuestionIsAbout",
      "SmokeTests/testWritesInTheAppsMessageBox",
    ],
  },
  pad: {
    model: "iPad Pro 11-inch (M5)",
    platform: IOS,
    differs: [
      "SmokeTests/testAddsAThreadOnceTheProjectsAreHidden",
      "SmokeTests/testAnswersByVoiceAndTakesItBack",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAnswersInOnesOwnWords",
      "SmokeTests/testAsksBeforeItMerges",
      "SmokeTests/testAuditsThePalette",
      "SmokeTests/testDoesACommandFromThePalette",
      "SmokeTests/testFoldsWhatWaitsInAnArchivedThread",
      "SmokeTests/testGivesTheCursorBackToTheMessage",
      "SmokeTests/testGoesBackAndForwardThroughThreads",
      "SmokeTests/testGoesBackToTheListFromAThread",
      "SmokeTests/testGoesOnToTheNextThread",
      "SmokeTests/testGoesToAThreadStartedFromThisOne",
      "SmokeTests/testGoesToTheFieldWithTheKeyboard",
      "SmokeTests/testHasAnAgentLookFromThePalette",
      "SmokeTests/testHasTheDetailsOverTheThreadBesideTheList",
      "SmokeTests/testHasTheDetailsWhereThereIsRoom",
      "SmokeTests/testHasTheThreadsOnTheFlatHalfOnly",
      "SmokeTests/testHidesTheListBesideAThreadOnlyThePageHas",
      "SmokeTests/testHidesTheListWithTheKeyboard",
      "SmokeTests/testIsCalmWhenNothingWaits",
      "SmokeTests/testKeepsTheBarsSignsLegible",
      "SmokeTests/testKeepsTheBoxFromThreadToThread",
      "SmokeTests/testKeepsTheKeyboard",
      "SmokeTests/testKeepsTheMessageBoxInViewBesideTheList",
      "SmokeTests/testKeepsTheTalkFromTabToTabAndInASheet",
      "SmokeTests/testKeepsTheThreadFromTabToTab",
      "SmokeTests/testKeepsTheThreadInItsPlaceBesideTheSidebars",
      "SmokeTests/testLaysTheListOverAnUprightThread",
      "SmokeTests/testLeavesTheJobsForANewThread",
      "SmokeTests/testMarksAThreadAsReadBesideIt",
      "SmokeTests/testMarksTheCardOfTheThreadBesideIt",
      "SmokeTests/testMaximizesWhatIsOpen",
      "SmokeTests/testNamesTheSearch",
      "SmokeTests/testOpensAThreadInItsOwnWindowAndReturns",
      "SmokeTests/testOpensAWebPageBesideTheThread",
      "SmokeTests/testOpensAndClosesTheHeaderOverAThread",
      "SmokeTests/testOpensTheSettingsOfBB",
      "SmokeTests/testPutsOffOneThing",
      "SmokeTests/testReadsATable",
      "SmokeTests/testReturnsToSmallThings",
      "SmokeTests/testSearchesForWhatThePaletteDoesNotHave",
      "SmokeTests/testShowsAThreadsFilesAndChanges",
      "SmokeTests/testShowsThePagesButtonsInTheBar",
      "SmokeTests/testShowsWhatAQuestionIsAbout",
      "SmokeTests/testShowsWhatWaitsInTheNextThread",
      "SmokeTests/testSwitchesToTheOtherThreadAndBack",
      "SmokeTests/testUnfoldsWhatAThreadWaitsFor",
      "SmokeTests/testWritesInTheAppsMessageBox",
      "SmokeTests/testWritesToTheThreadInFront",
    ],
  },
  vision: {
    model: "Apple Vision Pro",
    platform: VISIONOS,
    differs: [
      "SmokeTests/testAddsAServerAndOpensThreads",
      "SmokeTests/testAnswersByVoiceAndTakesItBack",
      "SmokeTests/testAnswersCardAfterCard",
      "SmokeTests/testAnswersInOnesOwnWords",
      "SmokeTests/testAttachesTheLatestScreenshots",
      "SmokeTests/testAuditsAPicture",
      "SmokeTests/testAuditsAThread",
      "SmokeTests/testAuditsProjects",
      "SmokeTests/testAuditsSearch",
      "SmokeTests/testAuditsTheDetails",
      "SmokeTests/testAuditsTheEmptyInbox",
      "SmokeTests/testAuditsTheInbox",
      "SmokeTests/testAuditsWork",
      "SmokeTests/testCountsWhatGoesOnInAThread",
      "SmokeTests/testDrawsOnADesign",
      "SmokeTests/testFindsAThreadByItsName",
      "SmokeTests/testGoesToAThreadStartedFromThisOne",
      "SmokeTests/testHandsBackALooseEnd",
      "SmokeTests/testHasTheDetailsWhereThereIsRoom",
      "SmokeTests/testHoldsThePlusForPhotos",
      "SmokeTests/testKeepsTheTalkFromTabToTabAndInASheet",
      "SmokeTests/testKeepsTheThreadFromTabToTab",
      "SmokeTests/testListsTheProjectsWithoutACoordinator",
      "SmokeTests/testMaximizesWhatIsOpen",
      "SmokeTests/testOpensAWebPageBesideTheThread",
      "SmokeTests/testOpensAndClosesTheHeaderOverAThread",
      "SmokeTests/testSaysWhatTheButtonsAroundTheWindowDo",
      "SmokeTests/testSendsAnotherWay",
      "SmokeTests/testShowsAThreadsFilesAndChanges",
      "SmokeTests/testShowsPicturesSideBySide",
      "SmokeTests/testShowsThePagesButtonsInTheBar",
      "SmokeTests/testShowsWhatAQuestionIsAbout",
      "SmokeTests/testShowsWhatWaitsInTheNextThread",
      "SmokeTests/testStartsANewThread",
      "SmokeTests/testTakesALastDrawingAlongFromTheMainWindow",
      "SmokeTests/testTakesASuggestion",
      "SmokeTests/testUnfoldsWhatAThreadWaitsFor",
      "SmokeTests/testWritesInTheAppsMessageBox",
    ],
  },
  watch: { model: "Apple Watch SE 3 (40mm)", platform: WATCHOS },
  ultra: {
    model: "Apple Watch Ultra 4 (49mm)",
    platform: WATCHOS,
    differs: ["SmokeTests/testShowsEachKindOfCard"],
  },
};

const LEFT_OUT_IN_CI = {
  "SharedMovieTests/makesARecordingFitWithoutCuttingIt()":
    "it encodes a film of noise, for which GitHub's Macs can take more than six minutes",
  "SmokeTests/testAnswersFromTheHomeScreen":
    "the widget's offer to undo stays five seconds, and GitHub's Macs are too slow for that",
  "SmokeTests/testAttachesTheLatestScreenshots":
    "adding pictures to the simulator's library takes minutes on GitHub's Macs, or never ends",
  "SmokeTests/testTicksThingsOffOnTheHomeScreen":
    "the widget's offer to undo stays five seconds, and GitHub's Macs are too slow for that",
  "ConversationViewTests/letsGoOfWhatIsFar(apart:)":
    "it wants a row drawn within 60 ms, and GitHub's Macs are too slow for that",
};

const PLATFORMS = {
  ...Object.fromEntries(
    Object.entries(SIMULATORS).map(([name, { platform }]) => [name, platform]),
  ),
  mac: MACOS,
};

const USAGE = `usage: node Scripts/test.mjs [options] [${Object.keys(PLATFORMS).join("|")} …]

Runs the unit and UI tests, on one simulator after the other. Waits its turn while
another checkout builds or has a simulator running. The iPhone Duo, the iPad and Apple
Vision Pro run only the UI tests of what differs on them. watch and ultra are the smallest and the
largest Apple Watch, with an app and tests of their own. mac is only built.

  --all                  every test on every simulator
  --brief                on the iPhone, a few UI tests that together touch each tab, a
                         thread, the Inbox and the details; elsewhere the unit tests
  --retry                gives each UI test that failed a second try, and says so
  --only <Suite[/test]>  only these tests, such as SmokeTests/testStartsANewThread;
                         of the watch app's only if you name watch or ultra
  --part <1/3>           only the first of three parts of a simulator's tests
  --build-only           builds for all to share, without a test
  --from <build>         a build from any checkout: its commit, a branch or a folder
  --no-build             the last build of this checkout
  --animated             with the system's animations at their own speed
  --clean                deletes this checkout's logs and results
  --delete-simulators    deletes the simulators, which all checkouts share`;

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    all: { type: "boolean", default: false },
    only: { type: "string", multiple: true, default: [] },
    brief: { type: "boolean", default: false },
    retry: { type: "boolean", default: false },
    part: { type: "string" },
    "build-only": { type: "boolean", default: false },
    from: { type: "string" },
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
const unknown = chosen.filter((name) => !(name in PLATFORMS));
const sources = ["build-only", "from", "no-build"].filter(
  (name) => options[name],
);
if (options.help || unknown.length > 0 || sources.length > 1) {
  console.log(USAGE);
  process.exit(options.help ? 0 : 1);
}
const part = options.part ? readPart(options.part) : null;
const platforms = [...new Set(chosen.map((name) => PLATFORMS[name]))];
const sdks = platforms.map(({ sdk }) => sdk);
const tested = chosen.filter((name) => name in SIMULATORS);
const isBuildOnly = options["build-only"] || tested.length === 0;

const running = new Set();
let booted = null;
let isPermitted = true;
let isStopping = false;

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
    const file = createWriteStream(path.join(RUN, log));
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

let waited = 0;
function wait(what, work) {
  const turn = async ({ waited: time }) => {
    waited += time;
    return work();
  };
  return inTurn(what, turn, { checkout: REPO });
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
  if (known) return { udid: known.udid, isNew: false };
  const udid = (await simctl("create", name, simulator.model)).trim();
  return { udid, isNew: true };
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
  if (IN_CI) return;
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

async function skipKeyboardTour(udid) {
  const shown = ["KeyboardDidShowProductivityTutorial", "-bool", "true"];
  const write = ["defaults", "write", "com.apple.keyboard.preferences"];
  await run(XCRUN, ["simctl", "spawn", udid, ...write, ...shown], {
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

function demoServer() {
  const home = homeOf(REPO);
  const folder = path.join(home, "apps/demo-server");
  const isBuilt = existsSync(path.join(folder, "dist"));
  const isOwn = home === REPO;
  if (!isBuilt && (!isOwn || options.from || options["no-build"]))
    throw new Error(
      `${folder} isn't built. In ${home}: pnpm exec turbo run build --filter=@bb/demo-server`,
    );
  return { folder, isOwn, isBuilt };
}

function buildDemoServer() {
  return need(
    path.join(REPO, "node_modules/.bin/turbo"),
    ["run", "build", "--filter=@bb/demo-server", "--output-logs=errors-only"],
    { cwd: REPO, log: "demo-server-build.log", env: withPnpm(REPO) },
  );
}

async function copySources() {
  mkdirSync(WORK_APP, { recursive: true });
  const packages = path.join(WORK, "packages");
  while (true) {
    const state = stateOf(REPO);
    await need("/usr/bin/rsync", [
      "-rlpc",
      "--delete",
      ...["/build", "*.xcodeproj", "/Config/Local.xcconfig"].flatMap((name) => [
        "--exclude",
        name,
      ]),
      `${APP}/`,
      `${WORK_APP}/`,
    ]);
    rmSync(packages, { force: true });
    symlinkSync(path.join(REPO, "packages"), packages);
    await need("xcodegen", ["generate", "--quiet"], { cwd: WORK_APP });
    if (stateOf(REPO).id === state.id) return state;
  }
}

async function build() {
  const { isOwn, isBuilt } = isBuildOnly ? {} : demoServer();
  const ready = buildOf(stateOf(REPO), sdks);
  if (ready && (isBuildOnly || isBuilt)) return ready;
  const began = Date.now();
  const built = await wait("build", async () => {
    if (isOwn) await buildDemoServer();
    if (ready) return ready;
    const state = await copySources();
    for (const platform of platforms) {
      const { sdk, modules, products = `Debug-${sdk}` } = platform;
      if (buildOf(state, [sdk])) continue;
      await buildFor(platform);
      const folder = productsIn(WORK, sdk);
      const kept = { state, checkout: CHECKOUT, sdk, products: folder };
      await keepBuild({ ...kept, source: WORK_APP });
      if (modules)
        keepModules(
          modules,
          path.join(folder, products),
          versionsFor(WORK_APP),
        );
    }
    const build = buildOf(state, sdks);
    await holdOn(build);
    return build;
  });
  console.log(`Built in ${clock(Date.now() - began - waited)}.`);
  return built;
}

function buildFor(platform) {
  const isForMac = platform === MACOS;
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
      path.join(WORK, platform.sdk),
      "-clonedSourcePackagesDirPath",
      path.join(WORK, "swift-packages"),
      "ARCHS=arm64",
      "COMPILER_INDEX_STORE_ENABLE=NO",
      "CODE_SIGN_IDENTITY=-",
      ...(isForMac
        ? ["CODE_SIGN_ENTITLEMENTS=", "AD_HOC_CODE_SIGNING_ALLOWED=YES"]
        : []),
      isForMac ? "build" : "build-for-testing",
    ],
    {
      cwd: WORK_APP,
      log: `build-${platform.sdk}.log`,
      patience: 60 * MINUTE,
    },
  );
}

function lastBuild() {
  const isHere = sdks.every((sdk) => existsSync(productsIn(BUILD, sdk)));
  return isHere ? findBuild(BUILD, sdks, REPO) : latestOf(CHECKOUT, sdks);
}

function chooseBuild() {
  if (options.from) return findBuild(options.from, sdks, REPO);
  return options["no-build"] ? lastBuild() : null;
}

async function testRunOf(build, platform) {
  const folder = productsIn(build.folder, platform.sdk);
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
  throw new Error(`${url} doesn't answer; see ${RUN}`);
}

async function startServers(app) {
  const { folder: server } = demoServer();
  const demo = await freePort();
  start(
    path.join(server, "node_modules/.bin/wrangler"),
    ["dev", "--local", "--persist-to", SERVER_DATA, "--port", String(demo)],
    { cwd: server, log: "demo-server.log" },
  );
  await answers(`http://127.0.0.1:${demo}/health`);
  const port = await freePort();
  start(
    process.execPath,
    ["UITests/stand-in-server.mjs", String(port), String(demo)],
    { cwd: app, log: "stand-in-server.log" },
  );
  await answers(`http://127.0.0.1:${port}/health`);
  return port;
}

function bundleOf(only, { unitTests, screenTests }) {
  if (only === unitTests) return only;
  const isScreenTest = only.startsWith("SmokeTests");
  return `${isScreenTest ? screenTests : unitTests}/${only}`;
}

function testsFor({ platform, brief = [platform.unitTests], differs = [] }) {
  if (options.only.length > 0) return options.only;
  if (options.brief) return brief;
  return options.all ? [] : differs;
}

function selectionFor(simulator, app) {
  const { unitTests, screens } = simulator.platform;
  return selectionOf({
    named: testsFor(simulator),
    all: screenTestsIn(path.join(app ?? APP, screens)),
    leftOut: IN_CI ? Object.keys(LEFT_OUT_IN_CI) : [],
    part,
    unitTests,
  });
}

function missingFrom(cases, only) {
  if (options.only.length > 0) return [];
  const names = new Set(cases.map((test) => test.name.replace(/\(.*$/u, "")));
  return only
    .map((test) => test.split("/")[1])
    .filter((test) => test && !names.has(test));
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
    state.began = Date.now();
    let output = "";
    const decoder = new TextDecoder();
    child.stdout.on("data", (chunk) => {
      state.latest = Date.now();
      state.tests.read(decoder.decode(chunk, { stream: true }));
      if (state.firstTest) return;
      output += chunk;
      if (HAS_STARTED.test(output)) state.firstTest = state.latest;
    });
    const timer = setInterval(() => {
      const now = Date.now();
      if (state.cut) {
        if (now - state.cutAt > TIMES.stop) stop(child);
        return;
      }
      state.cut = state.tests.startsNoApp
        ? "blind"
        : overdue({ ...state, isPermitted }, now);
      if (!state.cut) return;
      state.cutAt = now;
      if (state.firstTest) child.kill("SIGINT");
      else stop(child);
    }, SECOND);
    child.on("close", () => clearInterval(timer));
  };
}

async function test(name, port, build, { only, skip }, suffix) {
  const { model, platform } = SIMULATORS[name];
  await putAwayAll();
  const { udid, isNew } = await simulatorFor(SIMULATORS[name]);
  const results = path.join(RUN, `${name}${suffix}.xcresult`);
  const testRun = await testRunOf(build, platform);
  const state = { tests: followTests() };
  booted = udid;
  try {
    const boot = await timed(() =>
      need(XCRUN, ["simctl", "bootstatus", udid, "-b"], {
        patience: TIMES.start,
      }),
    );
    await letAppearanceChange(udid);
    await stopScreenTime(udid);
    await skipKeyboardTour(udid);
    if (!isNew) await forgetLastRun(udid, testRun, platform);
    const tests = await timed(() =>
      run(
        XCODEBUILD,
        [
          "-xctestrun",
          testRun,
          "-destination",
          `platform=${platform.name},id=${udid}`,
          "-derivedDataPath",
          DERIVED,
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
          ...only.map((test) => `-only-testing:${test}`),
          ...skip.map((test) => `-skip-testing:${test}`),
          "test-without-building",
        ],
        {
          log: `${name}${suffix}.log`,
          patience: 2 * TIMES.tests,
          watch: watchTests(state),
          env: {
            ...process.env,
            TEST_RUNNER_BB_SERVER: `http://127.0.0.1:${port}`,
            TEST_RUNNER_BB_CONNECT: `http://localhost:${port}`,
            ...(build.app && { TEST_RUNNER_BB_APP: build.app }),
            TEST_RUNNER_BB_ANIMATED: options.animated ? "1" : "0",
            TEST_RUNNER_BB_LINGERS: IN_CI ? "1" : "0",
            TEST_RUNNER_BB_PATIENCE: IN_CI ? "4" : "1",
            TEST_RUNNER_SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:
              String(UNIT_TESTS_AT_ONCE),
          },
        },
      ),
    );
    if (!state.firstTest && !isPermitted)
      throw new NoTestStarted(NO_PERMISSION);
    return {
      model,
      cases: withLogged(await readResults(results), state.tests),
      tests: state.tests,
      cut: state.cut,
      hasStarted: Boolean(state.firstTest),
      hasFinished: tests.result.code === 0,
      boot: boot.time,
      unit: Number(UNIT_TIME.exec(tests.result.output)?.[1] ?? 0) * SECOND,
    };
  } finally {
    await putAway(udid);
    booted = null;
  }
}

const REASONS = {
  blind: "The simulator starts no app any more",
  tests: `${TIMES.tests / MINUTE} minutes are over`,
  lost: "The runner of the UI tests broke off",
  silence: `Nothing was heard for ${TIMES.silence / MINUTE} minutes`,
};

async function testAll(name, port, build) {
  const { platform } = SIMULATORS[name];
  const settings = {
    mayRetry: (error) => !isStopping && !(error instanceof NoTestStarted),
    tell: console.log,
  };
  const attempt = (selection, part) =>
    twiceIfNeeded(
      (suffix) => test(name, port, build, selection, `${part}${suffix}`),
      settings,
    );
  const selection = selectionFor(SIMULATORS[name], build.app);
  const inBundles = (tests) => tests.map((one) => bundleOf(one, platform));
  const only = inBundles(selection.only);
  const skip = inBundles(selection.skip);
  const first = { ...(await attempt({ only, skip }, "")), selection };
  const isLost = options.retry && hasLostRunner(first, platform);
  const reason = first.tests.startsNoApp
    ? REASONS.blind
    : first.cut === "tests" || options.retry
      ? (REASONS[first.cut] ?? (isLost && REASONS.lost))
      : null;
  const rest = reason && !isStopping && restOf({ only, skip }, first, platform);
  if (!rest) {
    const failed =
      options.retry && !isStopping && failedOnScreen(first, platform);
    if (!failed?.length) return first;
    console.log(`  Trying once more what failed: ${failed.length}`);
    const second = await attempt({ only: failed, skip: [] }, "-retry");
    return { ...retried(first, second, platform), selection };
  }
  console.log(`  ${reason}. Going on with the rest after a restart.`);
  try {
    return {
      ...joined(first, await attempt(rest, "-rest"), platform),
      selection,
    };
  } catch (error) {
    if (isStopping) throw error;
    console.log(`  ${error.message.split("\n")[0]}`);
    return { ...first, cut: "start", hasFinished: false };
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
  const { model, cases, cut, again, hasStarted, hasFinished } = outcome;
  const { boot, unit, total } = outcome;
  const count = (result) =>
    cases.filter((test) => test.result === result).length;
  const onScreen = cases
    .filter((test) => /UITests$/u.test(test.bundle))
    .reduce((sum, test) => sum + (test.durationInSeconds ?? 0) * SECOND, 0);
  const failed = cases.filter((test) => test.result === "Failed");
  const missing = missingFrom(cases, outcome.selection.only);
  const isWhole = hasFinished && !cut && cases.length > 0;
  const isSound = isWhole && failed.length === 0 && missing.length === 0;
  const details = [
    ...(again ? [`  ↻ ${again} needed a second chance`] : []),
    ...(outcome.secondTries ?? []).flatMap((test) => [
      `  ↻ ${test.name} failed at first`,
      ...[...messages(test)].map((message) => `      ${message}`),
    ]),
    ...failed.flatMap((test) => [
      `  ✘ ${test.name}`,
      ...[...messages(test)].map((message) => `      ${message}`),
    ]),
    ...missing.map((test) => `  ✘ ${test} didn't run`),
    ...(isWhole || (failed.length > 0 && !cut)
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
  for (const folder of [SERVER_DATA, DERIVED])
    rmSync(folder, { recursive: true, force: true, maxRetries: 3 });
});

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, async () => {
    isStopping = true;
    stopAll();
    if (booted) await run(XCRUN, ["simctl", "shutdown", booted]);
    process.exit(1);
  });
}

if (options.clean || options["delete-simulators"]) {
  if (options["delete-simulators"]) await wait("simulator", deleteSimulators);
  if (options.clean) rmSync(BUILD, { recursive: true, force: true });
  process.exit(0);
}

const chosenBuild = chooseBuild();
mkdirSync(RUN, { recursive: true });
await noteRun(RUN);
console.log(`Logs: ${path.relative(process.cwd(), RUN)}`);

const shared = chosenBuild ?? (await build());
await holdOn(shared);
const age = shared.built ? `, from ${dayAndTime(shared.built)}` : "";
console.log(`Build ${shared.id}${age}.`);
if (isBuildOnly) process.exit();

const { output: security } = await run("/usr/sbin/DevToolsSecurity", [
  "-status",
]);
isPermitted = !security.includes("disabled");
if (!isPermitted)
  console.log(
    "Developer mode is off, so tests only start while an approval by password lasts.",
  );

const began = Date.now();
waited = 0;
const summaries = [];
try {
  const source = path.join(shared.folder, "app");
  const app = existsSync(source) ? source : null;
  const port = await startServers(app ?? APP);
  console.log(
    line(["", "passed", "failed", "skipped", "start", "unit", "UI", "total"]),
  );
  if (IN_CI && platforms.some((one) => one.unitTests === APP_TESTS.unitTests))
    for (const [test, reason] of Object.entries(LEFT_OUT_IN_CI))
      console.log(`Left out: ${test}, as ${reason}.`);
  for (const name of tested) {
    const { result, time } = await wait("simulator", () =>
      timed(() => testAll(name, port, { ...shared, app })),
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
  `\n${isSound ? "All passed" : "Some failed"} in ${clock(Date.now() - began - waited)}, after waiting ${clock(waited)}. Logs: ${path.relative(process.cwd(), RUN)}`,
);
process.exit(isSound ? 0 : 1);
