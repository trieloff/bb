import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  utimesSync,
  writeFileSync,
} from "node:fs";
import path from "node:path";
import { beforeEach, test } from "node:test";
import { makeFolder } from "./temporary.mjs";

const place = realpathSync(makeFolder("builds"));
const cache = path.join(place, "cache");
process.env.BB_VISION_CACHE = cache;
const {
  buildOf,
  buildsKept,
  clearOldBuilds,
  findBuild,
  holdOn,
  keepBuild,
  keepModules,
  lackOfModules,
  latestOf,
  modulesFor,
  packagesOf,
  productsIn,
  stateOf,
} = await import("./builds.mjs");
const { readNote, thisProcess, writeWhole } = await import("./queue.mjs");
const app = path.dirname(import.meta.dirname);
const repo = path.join(place, "repo");
const products = path.join(place, "products");
const git = (...args) =>
  execFileSync(
    "git",
    [
      ...[
        "-C",
        repo,
        "-c",
        "user.name=Ada",
        "-c",
        "user.email=ada@example.com",
      ],
      ...["-c", "commit.gpgsign=false", ...args],
    ],
    { encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] },
  ).trim();
const put = (file, text) => {
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
};

function commit(text) {
  put(path.join(repo, "apps/vision/Shop.swift"), text);
  git("add", "apps/vision/Shop.swift");
  git("commit", "--quiet", "--message", text);
  return stateOf(repo);
}

const keep = (state, sdk = "iphonesimulator", checkout = "~/shop") =>
  keepBuild({
    state,
    checkout,
    sdk,
    products,
    source: path.join(repo, "apps/vision"),
  });

const ids = () => buildsKept().map(({ id }) => id);

beforeEach(() => {
  rmSync(cache, { recursive: true, force: true });
  rmSync(repo, { recursive: true, force: true });
  mkdirSync(repo, { recursive: true });
  git("init", "--quiet", "--initial-branch", "main");
  put(path.join(products, "Shop.app/Shop"), "app");
});

test("marks a build of a tree with changes, each with its own mark", () => {
  const clean = commit("one");
  assert.deepEqual([clean.id, clean.hasChanges], [clean.commit, false]);
  const seen = new Set([clean.id]);
  const changes = [
    () => put(path.join(repo, "apps/vision/Shop.swift"), "edited"),
    () => put(path.join(repo, "apps/vision/New.swift"), "added"),
    () => put(path.join(repo, "apps/vision/New.swift"), "added again"),
  ];
  for (const change of changes) {
    change();
    const { id, hasChanges } = stateOf(repo);
    assert.ok(hasChanges && id.startsWith(`${clean.commit}-changed-`));
    assert.ok(!seen.has(id), id);
    seen.add(id);
  }
  git("checkout", "--quiet", ".");
  rmSync(path.join(repo, "apps/vision/New.swift"));
  put(path.join(repo, "elsewhere.txt"), "not in the app");
  assert.equal(stateOf(repo).id, clean.id);
});

test("finds a build by commit, branch, mark or folder", async () => {
  const state = commit("one");
  const clean = await keep(state);
  put(path.join(repo, "apps/vision/Shop.swift"), "edited");
  const changed = await keep(stateOf(repo), "iphonesimulator", "~/till");
  const found = (name) => findBuild(name, ["iphonesimulator"], repo).id;
  assert.equal(found(git("rev-parse", "HEAD")), clean.id);
  assert.equal(found(state.commit.slice(0, 7)), clean.id);
  assert.equal(found("main"), clean.id);
  assert.equal(found(changed.id), changed.id);
  assert.equal(found(changed.folder), changed.id);
  assert.equal(latestOf("~/till", ["iphonesimulator"]).id, changed.id);
  assert.throws(() => latestOf("~/other", ["iphonesimulator"]), /no build/u);
});

test("says what there is when the build asked for isn't", async () => {
  const state = commit("one");
  await keep(state);
  assert.throws(
    () => findBuild("main", ["xrsimulator"], repo),
    new RegExp(`no build of main for xrsimulator[^]*${state.id}  iphone`, "u"),
  );
  assert.throws(
    () => findBuild("0000000", ["iphonesimulator"], repo),
    /no build/u,
  );
  assert.throws(() => findBuild(repo, ["iphonesimulator"], repo), /no build/u);
  assert.equal(buildOf(state, ["iphonesimulator", "xrsimulator"]), null);
  await keep(state, "xrsimulator");
  assert.ok(buildOf(state, ["iphonesimulator", "xrsimulator"]));
});

test("keeps its own copy of what was built and of the sources", async () => {
  const build = await keep(commit("one"));
  put(path.join(products, "Shop.app/Shop"), "a later app");
  commit("two");
  const kept = productsIn(build.folder, "iphonesimulator");
  assert.equal(readFileSync(path.join(kept, "Shop.app/Shop"), "utf8"), "app");
  const source = path.join(build.folder, "app/Shop.swift");
  assert.equal(readFileSync(source, "utf8"), "one");
});

test("lets a checkout's build go for a newer one, unless it's in use", async () => {
  const used = await keep(commit("1"));
  await holdOn(used);
  const dead = await keep(commit("2"));
  const users = path.join(dead.folder, "users");
  mkdirSync(users);
  writeWhole(path.join(users, "1.json"), {
    ...(await thisProcess()),
    born: "long ago",
  });
  const third = await keep(commit("3"));
  assert.deepEqual(ids(), [third.id, used.id]);
  assert.ok(!existsSync(dead.folder));
  rmSync(path.join(used.folder, "users"), { recursive: true });
  const fourth = await keep(commit("4"));
  assert.deepEqual(ids(), [fourth.id]);
});

test("lets the oldest go once they take too much room", async () => {
  put(path.join(products, "Shop.app/Pictures"), "x".repeat(1024 ** 2));
  const phone = "iphonesimulator";
  const used = await keep(commit("1"), phone, "~/one");
  await holdOn(used);
  await keep(commit("2"), phone, "~/two");
  const third = await keep(commit("3"), phone, "~/three");
  const fourth = await keep(commit("4"), phone, "~/four");
  assert.equal(ids().length, 4);
  await clearOldBuilds(3.5 * 1024 ** 2);
  assert.deepEqual(ids(), [fourth.id, third.id, used.id]);
  rmSync(path.join(used.folder, "users"), { recursive: true });
  await clearOldBuilds(0);
  assert.deepEqual(ids(), [fourth.id]);
  rmSync(path.join(products, "Shop.app/Pictures"));
});

test("keeps the latest of each checkout for each platform, for a day", async () => {
  const [mac, phone] = ["macosx", "iphonesimulator"];
  const forMac = await keep(commit("1"), mac, "~/slow");
  const older = await keep(commit("2"), phone, "~/slow");
  const forPhone = await keep(commit("3"), phone, "~/slow");
  for (const text of ["4", "5", "6"]) await keep(commit(text));
  const [other] = ids();
  assert.deepEqual(ids(), [other, forPhone.id, forMac.id]);
  assert.ok(!existsSync(older.folder));
  const note = path.join(forMac.folder, "build.json");
  const yesterday = Date.now() - 25 * 60 * 60 * 1000;
  writeWhole(note, { ...readNote(note), built: yesterday });
  await clearOldBuilds();
  assert.deepEqual(ids(), [other, forPhone.id]);
});

test("keeps twelve at most", async () => {
  for (let n = 1; n <= 14; n += 1)
    await keep(commit(`${n}`), "iphonesimulator", `~/shop-${n}`);
  assert.equal(ids().length, 12);
});

test("doesn't take a build that was deleted meanwhile", async () => {
  const build = await keep(commit("one"));
  rmSync(build.folder, { recursive: true });
  await assert.rejects(holdOn(build), /just deleted/u);
});

test("clears what a build left that broke off", async () => {
  const rest = path.join(cache, "builds/abc/iphonesimulator.new/Shop");
  put(rest, "half");
  const state = commit("one");
  await keep(state);
  assert.ok(!existsSync(path.join(cache, "builds/abc")));
  assert.deepEqual(ids(), [state.id]);
});

const versions = { Cart: "1.0", swift: "6" };
const GIANT = "Giant.framework/Modules/Giant.swiftmodule";
function makeModules(of = versions) {
  put(path.join(products, "Cart.swiftmodule/arm64.swiftmodule"), "cart");
  put(path.join(products, "Till.swiftmodule"), "till");
  put(path.join(products, `${GIANT}/ios.swiftinterface`), "giant");
  put(path.join(products, "BBVision.swiftmodule/arm64.swiftmodule"), "app");
  keepModules("ios", products, of);
  return modulesFor("ios", of);
}

test("knows modules that are missing or empty", () => {
  assert.match(lackOfModules("ios", versions), /are missing/u);
  const folder = makeModules();
  assert.equal(lackOfModules("ios", versions), null);
  assert.ok(!existsSync(path.join(folder, "BBVision.swiftmodule")));
  assert.match(lackOfModules("mac", versions), /are missing/u);
  writeFileSync(path.join(folder, "Till.swiftmodule"), "");
  assert.match(lackOfModules("ios", versions), /Till/u);
  makeModules();
  rmSync(path.join(folder, "Cart.swiftmodule/arm64.swiftmodule"));
  assert.match(lackOfModules("ios", versions), /Cart/u);
  makeModules();
  rmSync(path.join(folder, GIANT, "ios.swiftinterface"));
  assert.match(lackOfModules("ios", versions), /Giant/u);
});

test("keeps the modules of each set of versions beside the others", () => {
  const others = { ...versions, Giant: "1" };
  const old = path.join(cache, "modules/ios/versions.json");
  put(old, "of the scripts before");
  const folder = makeModules();
  assert.match(lackOfModules("ios", others), /are missing/u);
  assert.notEqual(makeModules(others), folder);
  const { swift, Cart } = versions;
  assert.equal(modulesFor("ios", { swift, Cart }), folder);
  for (const known of [versions, others])
    assert.equal(lackOfModules("ios", known), null);
  assert.equal(readFileSync(old, "utf8"), "of the scripts before");
});

test("clears modules that weren't used for a week", () => {
  const [gone, used] = ["1", "2"].map((Cart) => ({ ...versions, Cart }));
  const long = new Date(Date.now() - 8 * 24 * 60 * 60 * 1000);
  for (const known of [gone, used])
    utimesSync(path.join(makeModules(known), "versions.json"), long, long);
  const old = path.join(cache, "modules/ios/versions.json");
  put(old, "of the scripts before");
  utimesSync(old, long, long);
  assert.equal(lackOfModules("ios", used), null);
  makeModules();
  assert.match(lackOfModules("ios", gone), /are missing/u);
  assert.equal(lackOfModules("ios", used), null);
  assert.ok(existsSync(old));
});

test("reads the packages' versions, or fails", () => {
  const project = readFileSync(path.join(app, "project.yml"), "utf8");
  const packages = packagesOf(project, app);
  assert.deepEqual(Object.keys(packages), [
    "A2UISwiftCore",
    "JSONSchema",
    "Signs",
  ]);
  assert.match(packages.A2UISwiftCore, /^[0-9a-f]{40}$/u);
  assert.throws(() => packagesOf("targets:\n  Shop:\n    type: app\n"));
});

test("goes by the code of a package that's in the checkout", () => {
  const own = "packages:\n  Shop:\n    path: Shop\n";
  assert.throws(() => packagesOf(own, place));
  put(path.join(place, "Shop/Package.swift"), "let package = 1");
  put(path.join(place, "Shop/Sources/Cart.swift"), "struct Cart {}");
  const { Shop: before } = packagesOf(own, place);
  assert.equal(packagesOf(own, place).Shop, before);
  put(path.join(place, "Shop/Sources/Cart.swift"), "struct Cart { }");
  assert.notEqual(packagesOf(own, place).Shop, before);
});
