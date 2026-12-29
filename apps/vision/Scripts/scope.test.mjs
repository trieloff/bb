import assert from "node:assert/strict";
import { test } from "node:test";
import { loadedBy, scopeOf } from "./scope.mjs";

const macsFor = (files, more) => {
  const event = "pull_request";
  const { builds, tests } = scopeOf({ event, files, ...more });
  return [...builds, ...tests].map(({ name }) => name);
};
const ALL = [
  "Apple Vision Pro",
  "Mac",
  "iPhone",
  "Apple Watch",
  "iPhone (screens)",
];

test("takes all Macs for the app, its tests and what runs them", () => {
  for (const file of [
    "apps/vision/Sources/Shop.swift",
    "apps/vision/UITests/stand-in-shop.mjs",
    "apps/vision/Scripts/test.mjs",
    "apps/vision/Scripts/parts.mjs",
    "apps/vision/Scripts/queue.mjs",
    "apps/vision/push/samples/shop.json",
    "packages/vision-timeline/src/index.ts",
    ".github/workflows/fork-ci.yml",
    ".github/actions/test-vision/action.yml",
  ])
    assert.deepEqual(macsFor(["apps/vision/README.md", file]), ALL, file);
});

test("takes one for scripts the tests go without, and none for what Linux checks", () => {
  const script = "apps/vision/Scripts/check.mjs";
  assert.deepEqual(macsFor([script, "apps/vision/README.md"]), ["Mac"]);
  assert.deepEqual(macsFor(["apps/vision/README.md"]), []);
  assert.deepEqual(macsFor(["apps/vision/push/src/apns.ts"]), []);
  assert.deepEqual(macsFor([".github/workflows/fork-reviews.yml"]), []);
});

test("takes none for a draft, and all if it can't tell what changed", () => {
  const files = ["apps/vision/Sources/Shop.swift"];
  assert.deepEqual(macsFor(files, { isDraft: true }), []);
  assert.deepEqual(macsFor([]), ALL);
  assert.deepEqual(macsFor([], { event: "workflow_dispatch" }), ALL);
});

test("goes without the screens after a merge, one of each at a time", () => {
  const merged = scopeOf({ event: "push", files: [] });
  assert.equal(merged.macs, 1);
  assert.deepEqual(macsFor([], { event: "push" }), ALL.slice(0, -1));
  assert.ok(!scopeOf({ event: "push", isTwin: true, files: [] }).runs);
});

test("knows what test.mjs loads, also by way of another script", () => {
  const loaded = loadedBy("test.mjs");
  for (const script of ["test", "attempts", "builds", "results", "runs"])
    assert.ok(loaded.has(`${script}.mjs`), script);
  assert.ok(!loaded.has("check.mjs") && !loaded.has("tree.mjs"));
  assert.deepEqual([...loadedBy("tree.mjs")], ["tree.mjs", "packages.mjs"]);
});
