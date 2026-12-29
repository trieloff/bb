import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { after, beforeEach, test } from "node:test";
import { filesOf, targetsFor } from "./project.mjs";

const place = realpathSync(
  mkdtempSync(path.join(os.tmpdir(), "bb-vision-check-test-")),
);
const app = path.join(place, "shop");
const put = (file, text = "") => {
  mkdirSync(path.dirname(path.join(app, file)), { recursive: true });
  writeFileSync(path.join(app, file), text);
};

beforeEach(() => {
  rmSync(app, { recursive: true, force: true });
  mkdirSync(app, { recursive: true });
});
after(() => rmSync(place, { recursive: true, force: true }));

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

test("waits for another check", { skip: Boolean(process.env.CI) }, async () => {
  makeShop();
  mkdirSync(cache, { recursive: true });
  const other = spawn(
    "/usr/bin/lockf",
    [
      ...["-k", path.join(cache, "check.lock")],
      ...["/bin/sh", "-c", "echo held; exec cat"],
    ],
    { stdio: ["pipe", "pipe", "inherit"] },
  );
  await once(other.stdout, "data");
  const mine = spawn(
    process.execPath,
    [path.join(app, "Scripts/check.mjs"), "ios"],
    { env: { ...process.env, BB_VISION_CACHE: cache } },
  );
  let said = "";
  mine.stdout.setEncoding("utf8").on("data", (words) => (said += words));
  await once(mine.stdout, "data");
  assert.equal(said, "Waiting for another check\n");
  other.stdin.end();
  const [status] = await once(mine, "close");
  assert.equal(status, 0, said);
  assert.match(said, /✔ ios ShopTests,/u);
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
