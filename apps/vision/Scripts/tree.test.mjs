import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import {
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
