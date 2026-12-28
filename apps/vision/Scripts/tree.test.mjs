import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import {
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readlinkSync,
  realpathSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { after, test } from "node:test";
import { homeOf, linkPackages } from "./packages.mjs";

const place = realpathSync(
  mkdtempSync(path.join(os.tmpdir(), "bb-vision-tree-")),
);
after(() => rmSync(place, { recursive: true, force: true }));

const home = path.join(place, "home");
const tree = path.join(place, "tree");
const put = (file, text) => {
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
};
const link = (target, from) => {
  mkdirSync(path.dirname(from), { recursive: true });
  symlinkSync(path.relative(path.dirname(from), target), from);
};

test("links what was installed, and the tree's own packages to the tree", () => {
  const stored = path.join(
    home,
    "node_modules/.pnpm/esbuild@1/node_modules/esbuild",
  );
  put(path.join(stored, "index.js"), "");
  const timeline = "packages/vision-timeline";
  for (const root of [home, tree])
    for (const name of [timeline, "packages/cart", "packages/till"])
      put(path.join(root, name, "index.js"), root);
  const modules = path.join(home, timeline, "node_modules");
  link(stored, path.join(modules, "esbuild"));
  put(path.join(modules, ".bin/esbuild"), "");
  put(path.join(modules, ".vite/cache"), "");
  link(path.join(home, "packages/cart"), path.join(modules, "@shop/cart"));
  link(path.join(home, "packages/gone"), path.join(modules, "@shop/gone"));
  mkdirSync(path.join(home, "packages/gone"));
  const further = path.join(home, "packages/cart/node_modules/@shop/till");
  link(path.join(home, "packages/till"), further);

  assert.throws(() => homeOf(tree), /has no packages/u);
  linkPackages(home, tree);
  linkPackages(home, tree);
  assert.deepEqual([homeOf(home), homeOf(tree)], [home, home]);
  const linked = path.join(tree, timeline, "node_modules");
  const read = (name) => readFileSync(path.join(linked, name), "utf8");
  assert.equal(read("@shop/cart/index.js"), tree);
  assert.equal(read("@shop/cart/node_modules/@shop/till/index.js"), tree);
  assert.equal(
    readlinkSync(path.join(linked, ".bin")),
    path.join(modules, ".bin"),
  );
  assert.throws(() => read(".vite/cache"));
  assert.throws(() => readlinkSync(path.join(linked, "@shop/gone")));
});

test("says how it is used without making a tree", () => {
  const usage = execFileSync(
    process.execPath,
    [path.join(import.meta.dirname, "tree.mjs"), "--help"],
    { encoding: "utf8" },
  );
  assert.match(usage, /tree\.mjs <branch> \[base\]/u);
});

test("leaves no branch behind when the folder is taken", () => {
  const repo = path.join(place, "shop");
  const git = (...args) =>
    spawnSync(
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
      { encoding: "utf8" },
    );
  const scripts = path.join(repo, "apps/vision/Scripts");
  cpSync(import.meta.dirname, scripts, { recursive: true });
  const stored = "node_modules/.pnpm/esbuild@1/node_modules/esbuild";
  put(path.join(repo, stored, "index.js"), "");
  const modules = path.join(repo, "packages/vision-timeline/node_modules");
  link(path.join(repo, stored), path.join(modules, "esbuild"));
  git("init", "--quiet", "--initial-branch", "main");
  git("add", "apps/vision/Scripts/tree.mjs");
  git("commit", "--quiet", "--message", "Open the shop");
  const taken = path.join(place, "taken");
  put(path.join(taken, "note.txt"), "mine");
  const make = (...args) =>
    spawnSync(process.execPath, [path.join(scripts, "tree.mjs"), ...args], {
      encoding: "utf8",
    });
  const branches = () =>
    git(
      "for-each-ref",
      "--format=%(refname:short)",
      "refs/heads",
    ).stdout.trim();

  assert.equal(make("feat/till", "main", "--at", taken).status, 1);
  assert.equal(branches(), "main");
  assert.match(make("feat/till", "gone").stderr, /no gone to begin at/u);
  git("branch", "feat/cart");
  assert.equal(make("feat/cart", "--at", taken).status, 1);
  assert.equal(branches(), "feat/cart\nmain");
  const free = path.join(place, "free");
  const again = make("feat/till", "main", "--at", free);
  assert.equal(again.status, 0, again.stderr);
  assert.ok(existsSync(path.join(free, "apps/vision/Scripts/tree.mjs")));
  assert.equal(readFileSync(path.join(taken, "note.txt"), "utf8"), "mine");
});
