import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  globSync,
  lstatSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  readlinkSync,
  renameSync,
  rmSync,
  statSync,
  utimesSync,
} from "node:fs";
import path from "node:path";
import { setTimeout as pause } from "node:timers/promises";
import {
  CACHE,
  livingOf,
  readNote,
  thisProcess,
  writeWhole,
} from "./queue.mjs";

const BUILDS = path.join(CACHE, "builds");
const MODULES = path.join(CACHE, "modules");
const NOTE = "build.json";
const NOTE_OF_MODULES = "versions.json";
const MOST_KEPT = 2;
const LARGEST = 1024 ** 3;
const DAY = 24 * 60 * 60 * 1000;
const MODULES_KEPT = 7 * DAY;
const BUILT_FROM = ["apps/vision", "packages"];

const git = (repo, ...args) =>
  execFileSync("git", ["-C", repo, ...args], {
    encoding: "utf8",
    maxBuffer: 1024 ** 3,
    stdio: ["ignore", "pipe", "ignore"],
  });

function commitOf(repo, name) {
  try {
    const commit = `${name}^{commit}`;
    return git(repo, "rev-parse", "--verify", "--short=12", commit).trim();
  } catch {
    return null;
  }
}

function contentOf(file) {
  return lstatSync(file).isSymbolicLink()
    ? readlinkSync(file)
    : readFileSync(file);
}

export function stateOf(repo) {
  const commit = commitOf(repo, "HEAD");
  if (!commit) throw new Error(`${repo} is no checkout`);
  const changes = git(
    repo,
    ...["diff", "HEAD", "--binary", "--no-ext-diff", "--no-textconv", "--"],
    ...BUILT_FROM,
  );
  const added = git(
    repo,
    ...["ls-files", "--others", "--exclude-standard", "-z", "--"],
    ...BUILT_FROM,
  )
    .split("\0")
    .filter(Boolean);
  if (!changes && added.length === 0)
    return { id: commit, commit, hasChanges: false };
  const mark = createHash("sha256").update(changes);
  for (const file of added)
    mark.update(`\0${file}\0`).update(contentOf(path.join(repo, file)));
  const id = `${commit}-changed-${mark.digest("hex").slice(0, 6)}`;
  return { id, commit, hasChanges: true };
}

export const productsIn = (folder, sdk) =>
  path.join(folder, sdk, "Build/Products");

const hasAll = ({ folder }, sdks) =>
  sdks.every((sdk) => existsSync(productsIn(folder, sdk)));

export function buildsKept() {
  if (!existsSync(BUILDS)) return [];
  return readdirSync(BUILDS)
    .filter((name) => !name.startsWith("."))
    .map((name) => path.join(BUILDS, name))
    .map((folder) => ({ folder, ...readNote(path.join(folder, NOTE)) }))
    .filter(({ id }) => id)
    .sort((a, b) => b.built - a.built);
}

export const dayAndTime = (time) =>
  new Date(time).toLocaleString("sv").slice(0, 16);

const sdksIn = (folder) =>
  readdirSync(folder).filter((sdk) => existsSync(productsIn(folder, sdk)));

function listed({ id, checkout, built, folder }) {
  const sdks = sdksIn(folder);
  return `  ${id}  ${sdks.join(", ")}  ${dayAndTime(built)}  ${checkout}`;
}

function none(what) {
  const kept = buildsKept().map(listed);
  return new Error(
    [
      `There's no ${what}.`,
      ...(kept.length > 0 ? ["Kept are:"] : []),
      ...kept,
    ].join("\n"),
  );
}

export function findBuild(name, sdks, repo) {
  const folder = path.resolve(name);
  if (existsSync(folder) && statSync(folder).isDirectory()) {
    const known = buildsKept().find((build) => build.folder === folder);
    const build = known ?? { id: folder, folder };
    if (hasAll(build, sdks)) return build;
    throw none(`build for ${sdks.join(" and ")} in ${folder}`);
  }
  const commit = commitOf(repo, name) ?? name;
  const matching = buildsKept()
    .filter(({ id }) => id === name || id.startsWith(commit))
    .filter((build) => hasAll(build, sdks))
    .sort(
      (a, b) =>
        (b.id === name) - (a.id === name) || a.hasChanges - b.hasChanges,
    );
  if (matching.length === 0)
    throw none(`build of ${name} for ${sdks.join(" and ")}`);
  return matching[0];
}

export function buildOf({ id }, sdks) {
  return (
    buildsKept().find((build) => build.id === id && hasAll(build, sdks)) ?? null
  );
}

export function latestOf(checkout, sdks) {
  const build = buildsKept().find(
    (kept) => kept.checkout === checkout && hasAll(kept, sdks),
  );
  if (!build) throw none(`build of ${checkout} for ${sdks.join(" and ")}`);
  return build;
}

const inUse = new Set();
process.on("exit", () => {
  for (const mark of inUse) rmSync(mark, { force: true });
});

export async function holdOn(build) {
  if (!build.built) return;
  const users = path.join(build.folder, "users");
  const mark = path.join(users, `${process.pid}.json`);
  const me = await thisProcess();
  for (let tries = 0; tries < 10; tries += 1) {
    if (tries > 0) await pause(500);
    try {
      if (!existsSync(users)) mkdirSync(users);
      writeWhole(mark, me);
    } catch (error) {
      if (!["ENOENT", "EEXIST"].includes(error.code)) throw error;
    }
    if (existsSync(path.join(build.folder, NOTE)) && existsSync(mark)) {
      inUse.add(mark);
      return;
    }
  }
  throw new Error(`The build ${build.id} was just deleted.`);
}

const usersOf = (folder) =>
  existsSync(path.join(folder, "users"))
    ? readdirSync(path.join(folder, "users"))
        .filter((name) => !name.startsWith("."))
        .map((name) => readNote(path.join(folder, "users", name)))
        .filter(Boolean)
    : [];

function outdated(kept, now = Date.now()) {
  const covered = new Set();
  let staying = 0;
  return kept.filter(({ folder, checkout, built }) => {
    const own = sdksIn(folder).map((sdk) => `${sdk} ${checkout}`);
    const isLatest = own.some((name) => !covered.has(name));
    for (const name of own) covered.add(name);
    if (!isLatest || now - built > DAY) return true;
    staying += 1;
    return staying > MOST_KEPT;
  });
}

function sizeOf(folder) {
  const options = { encoding: "utf8" };
  const size = execFileSync("/usr/bin/du", ["-sk", folder], options);
  return Number.parseInt(size, 10) * 1024;
}

async function removeUnused(folder) {
  const leaving = path.join(BUILDS, `.leaving-${path.basename(folder)}`);
  renameSync(folder, leaving);
  if ((await livingOf(usersOf(leaving))).length > 0) {
    renameSync(leaving, folder);
    return false;
  }
  rmSync(leaving, { recursive: true, force: true });
  return true;
}

export async function clearOldBuilds(largest = LARGEST) {
  const kept = buildsKept();
  const known = new Set(kept.map(({ folder }) => folder));
  for (const name of readdirSync(BUILDS)) {
    const folder = path.join(BUILDS, name);
    if (!known.has(folder)) rmSync(folder, { recursive: true, force: true });
  }
  for (const { folder } of outdated(kept)) await removeUnused(folder);
  const left = buildsKept().map(({ folder }) => ({
    folder,
    size: sizeOf(folder),
  }));
  let total = left.reduce((sum, { size }) => sum + size, 0);
  for (const { folder, size } of left.slice(1).reverse()) {
    if (total <= largest) break;
    if (await removeUnused(folder)) total -= size;
  }
}

function clone(from, to) {
  const draft = `${to}.new`;
  rmSync(draft, { recursive: true, force: true });
  execFileSync("/bin/cp", ["-cRp", from, draft]);
  rmSync(to, { recursive: true, force: true });
  renameSync(draft, to);
}

export async function keepBuild({ state, checkout, sdk, products, source }) {
  const folder = path.join(BUILDS, state.id);
  mkdirSync(path.join(folder, sdk, "Build"), { recursive: true });
  clone(products, productsIn(folder, sdk));
  if (!existsSync(path.join(folder, "app")))
    clone(source, path.join(folder, "app"));
  writeWhole(path.join(folder, NOTE), {
    ...state,
    checkout,
    built: Date.now(),
  });
  await clearOldBuilds();
  return buildOf(state, [sdk]);
}

function codeOf(folder) {
  const files = globSync(["Package.swift", "Sources/**/*.swift"], {
    cwd: folder,
  }).sort();
  if (files.length === 0) return undefined;
  const mark = createHash("sha256");
  for (const file of files)
    mark.update(`\0${file}\0`).update(readFileSync(path.join(folder, file)));
  return mark.digest("hex").slice(0, 12);
}

export function packagesOf(project, app) {
  const [, block] = /^packages:\n((?:(?: .*|#.*)?\n)+)/mu.exec(project) ?? [];
  const packages = [
    ...(block ?? "").matchAll(/^ {2}(\w+):\n((?: {4}.*\n)+)/gmu),
  ].map(([, name, lines]) => {
    const [, key, value] =
      /^ {4}(revision|exactVersion|version|from|branch|path): *(\S+)/mu.exec(
        lines,
      ) ?? [];
    return [name, key === "path" ? codeOf(path.join(app, value)) : value];
  });
  if (packages.length === 0 || packages.some(([, version]) => !version))
    throw new Error("Can't read the packages' versions in project.yml");
  return Object.fromEntries(packages);
}

export function versionsFor(app) {
  const compiler = execFileSync("/usr/bin/xcrun", ["swiftc", "--version"], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "ignore"],
  });
  const [, swift] = /Apple Swift version ([^\n]+)/u.exec(compiler) ?? [];
  if (!swift) throw new Error("Can't tell the version of Swift");
  const project = readFileSync(path.join(app, "project.yml"), "utf8");
  return { ...packagesOf(project, app), swift };
}

const digestOf = (text) =>
  createHash("sha256").update(text).digest("hex").slice(0, 8);

export function modulesFor(platform, versions) {
  const mark = digestOf(JSON.stringify(Object.entries(versions).sort()));
  return path.join(MODULES, `${platform}-${mark}`);
}

const modulesIn = (folder) =>
  readdirSync(folder)
    .filter((name) => /\.(?:swiftmodule|framework)$/u.test(name))
    .filter((name) => !name.startsWith("BBVision"));

function isWhole(module) {
  const { name, ext } = path.parse(module);
  if (ext === ".framework")
    return isWhole(path.join(module, "Modules", `${name}.swiftmodule`));
  if (!existsSync(module)) return false;
  if (!statSync(module).isDirectory()) return statSync(module).size > 0;
  return readdirSync(module).some(
    (name) =>
      /\.swift(?:module|interface)$/u.test(name) &&
      statSync(path.join(module, name)).size > 0,
  );
}

function clearOldModules(now = Date.now()) {
  for (const name of readdirSync(MODULES)) {
    if (!/^[a-z]+-[0-9a-f]{8}(?:\.new|\.old)?$/u.test(name)) continue;
    const folder = path.join(MODULES, name);
    const note = path.join(folder, NOTE_OF_MODULES);
    const { mtimeMs } = statSync(existsSync(note) ? note : folder);
    if (now - mtimeMs > MODULES_KEPT)
      rmSync(folder, { recursive: true, force: true });
  }
}

export function keepModules(platform, products, versions) {
  const modules = modulesIn(products);
  if (modules.length === 0) throw new Error(`No modules in ${products}`);
  const folder = modulesFor(platform, versions);
  const [draft, old] = [`${folder}.new`, `${folder}.old`];
  for (const rest of [draft, old])
    rmSync(rest, { recursive: true, force: true });
  mkdirSync(draft, { recursive: true });
  for (const module of modules)
    execFileSync("/bin/cp", [
      "-cRp",
      path.join(products, module),
      path.join(draft, module),
    ]);
  writeWhole(path.join(draft, NOTE_OF_MODULES), { versions, modules });
  if (existsSync(folder)) renameSync(folder, old);
  renameSync(draft, folder);
  rmSync(old, { recursive: true, force: true });
  clearOldModules();
}

export function lackOfModules(platform, versions) {
  const folder = modulesFor(platform, versions);
  const note = path.join(folder, NOTE_OF_MODULES);
  const { modules } = readNote(note) ?? {};
  if (!modules?.length)
    return "For these versions, the packages' modules are missing";
  const gone = modules.filter((name) => !isWhole(path.join(folder, name)));
  if (gone.length > 0) return `Missing of the packages: ${gone.join(", ")}`;
  const now = new Date();
  utimesSync(note, now, now);
  return null;
}
