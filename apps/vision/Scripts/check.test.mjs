import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  cpSync,
  mkdirSync,
  readdirSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import path from "node:path";
import { afterEach, beforeEach, test } from "node:test";
import { setTimeout as pause } from "node:timers/promises";
import { filesOf, targetsFor } from "./project.mjs";
import { makeFolder } from "./temporary.mjs";

const place = realpathSync(makeFolder("check-test"));
const app = path.join(place, "shop");
const put = (file, text = "") => {
  mkdirSync(path.dirname(path.join(app, file)), { recursive: true });
  writeFileSync(path.join(app, file), text);
};

beforeEach(() => {
  rmSync(app, { recursive: true, force: true });
  mkdirSync(app, { recursive: true });
});

const files = (sources, destination = "iOS") =>
  filesOf(app, "Shop", { sources }, destination);

test("takes the files the project names for a platform", () => {
  for (const name of [
    "Cart",
    "Car/Dash",
    "Car/Deep/Seat",
    "Phone/Tab",
    "Trial",
  ])
    put(`Sources/${name}.swift`);
  put("Sources/notes.md");
  put("Talk/Line.swift");
  put("Talk/Trial.swift");
  put("Samples/Sample.swift");
  const sources = [
    { path: "Sources", excludes: ["Car", "Phone", "Tri*.swift"] },
    { path: "Sources/Phone", destinationFilters: ["iOS", "macCatalyst"] },
    { path: "Sources/Car", includes: ["Deep"], destinationFilters: ["iOS"] },
    { path: "Talk", excludes: ["Trial.swift"] },
    "Talk/Line.swift",
    { path: "Samples", type: "folder", buildPhase: "resources" },
    { path: "Gone/page.js", buildPhase: "resources" },
  ];
  const all = ["Sources/Cart.swift", "Talk/Line.swift"];
  assert.deepEqual(files(sources, "visionOS"), all);
  assert.deepEqual(
    files(sources),
    [...all, "Sources/Car/Deep/Seat.swift", "Sources/Phone/Tab.swift"].sort(),
  );
});

test("fails on files it can't find or read, instead of leaving them out", () => {
  put("Sources/Cart.swift");
  assert.throws(() => files(["Gone"]), /nothing at Gone/u);
  assert.throws(
    () => files([{ path: "Sources", includes: ["Till.swift"] }]),
    /no Till\.swift in Sources/u,
  );
  assert.throws(
    () => files([{ path: "Sources", platformFilter: "iOS" }]),
    /can't read platformFilter/u,
  );
  assert.throws(() => files([]), /no files/u);
});

test("fails on a target that is for no platform it knows", () => {
  const project = {
    options: { deploymentTarget: { iOS: "26.0" } },
    settings: { base: { SWIFT_VERSION: "6.0" } },
    targets: { Till: { type: "application", platform: "tvOS" } },
  };
  assert.throws(() => targetsFor(project, "iOS", ["iOS"]), /Till/u);
});

function makeShop({ dependencies = "", ...changed } = {}) {
  cpSync(import.meta.dirname, path.join(app, "Scripts"), { recursive: true });
  put(
    "project.yml",
    `name: Shop
options:
  deploymentTarget:
    iOS: "26.0"
settings:
  base:
    SWIFT_VERSION: "6.0"
packages:
  Till:
    url: https://example.com/till
    exactVersion: 1.0.0
targets:
  Shop:
    type: application
    platform: iOS
    sources: [Sources]
${dependencies}  ShopTests:
    type: bundle.unit-test
    platform: iOS
    sources: [Tests]
    dependencies:
      - target: Shop
`,
  );
  const code = {
    "Sources/Cart.swift": "struct Cart { var count = 1 }",
    "Tests/CartTests.swift": `import Testing
@testable import Shop
@Test func counts() { #expect(Cart().count == 1) }`,
    ...changed,
  };
  for (const [file, text] of Object.entries(code)) put(file, text);
}

const cache = path.join(place, "cache");

function check() {
  const { status, stdout, stderr } = spawnSync(
    process.execPath,
    [path.join(app, "Scripts/check.mjs"), "ios"],
    { encoding: "utf8", env: { ...process.env, BB_VISION_CACHE: cache } },
  );
  return { status, said: stdout + stderr };
}

const isInCI = { skip: Boolean(process.env.CI) };

async function hold(name) {
  mkdirSync(cache, { recursive: true });
  const lock = path.join(cache, name);
  const args = ["-k", lock, "/bin/sh", "-c", "echo held; exec cat"];
  const other = spawn("/usr/bin/lockf", args, {
    stdio: ["pipe", "pipe", "inherit"],
  });
  children.add(other);
  await once(other.stdout, "data");
  return async () => {
    other.stdin.end();
    await once(other, "close");
  };
}

const children = new Set();
afterEach(() => {
  for (const child of children) child.kill("SIGKILL");
  children.clear();
});

function startCheck(more) {
  const mine = spawn(
    process.execPath,
    [path.join(app, "Scripts/check.mjs"), "ios"],
    { env: { ...process.env, BB_VISION_CACHE: cache, ...more } },
  );
  children.add(mine);
  mine.said = "";
  for (const stream of [mine.stdout, mine.stderr])
    stream.setEncoding("utf8").on("data", (words) => (mine.said += words));
  mine.ended = once(mine, "close");
  return mine;
}

async function until(isSo) {
  const end = Date.now() + 60_000;
  while (!isSo()) {
    assert.ok(Date.now() < end, `Never happened: ${isSo}`);
    await pause(20);
  }
}

test("runs beside one other check, and waits for two", isInCI, async () => {
  makeShop();
  const letGo = await hold("check.lock");
  assert.equal(check().status, 0);
  const letTheSecondGo = await hold("check-2.lock");
  const next = startCheck();
  await until(() => next.said.includes("\n"));
  assert.equal(next.said, "Waiting: 1 check is ahead, and 2 run at once\n");
  const later = startCheck();
  await until(() => later.said.includes("\n"));
  const last = startCheck();
  await until(() => last.said.includes("\n"));
  assert.equal(last.said, "Waiting: 2 checks are ahead, and 2 run at once\n");
  last.kill("SIGTERM");
  assert.deepEqual(await last.ended, [143, null]);
  await letTheSecondGo();
  for (const one of [next, later]) {
    assert.deepEqual(await one.ended, [0, null], one.said);
    assert.match(one.said, /✔ ios ShopTests,/u);
  }
  await letGo();
  assert.deepEqual(readdirSync(path.join(cache, "checks")), []);
});

test("leaves nothing behind when it's stopped", async () => {
  makeShop();
  const temporary = path.join(place, "temporary");
  mkdirSync(temporary);
  const mine = startCheck({ TMPDIR: temporary });
  const left = () =>
    readdirSync(temporary).filter((name) => name.startsWith("bb-vision-"));
  await until(() => left().length > 0);
  mine.kill("SIGTERM");
  assert.deepEqual(await mine.ended, [143, null], mine.said);
  assert.deepEqual(left(), []);
});

test("checks the tests against the app", () => {
  makeShop();
  const good = check();
  assert.equal(good.status, 0, good.said);
  assert.match(good.said, /✔ ios Shop,[^]*✔ ios ShopTests,/u);
  put("Tests/CartTests.swift", "@testable import Shop\nlet total = Cart().sum");
  const bad = check();
  assert.equal(bad.status, 1, bad.said);
  assert.match(bad.said, /✔ ios Shop,[^]*✘ ios ShopTests,[^]*'sum'/u);
});

test("doesn't pass tests of an app with errors", () => {
  makeShop({ "Sources/Cart.swift": 'let count: Int = "one"' });
  const { status, said } = check();
  assert.equal(status, 1, said);
  assert.match(said, /✘ ios ShopTests,.*\nNot checked, as Shop has errors/u);
});

test("fails without the packages' modules", () => {
  makeShop({
    dependencies: "    dependencies:\n      - package: Till\n",
  });
  const { status, said } = check();
  assert.equal(status, 1, said);
  assert.match(said, /modules are missing\. A build brings them/u);
  assert.ok(!said.includes("✔"), said);
});
