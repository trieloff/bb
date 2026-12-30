import assert from "node:assert/strict";
import { test } from "node:test";
import { loadedBy, scopeOf } from "./scope.mjs";

const PHONE = "iPhone";
const MACS = "Mac and Apple Vision Pro";
const WITH_WATCH = "Mac, Apple Vision Pro and Apple Watch";
const macsFor = (files, more) => {
  const event = "pull_request";
  return scopeOf({ event, files, ...more }).macs.map(({ name }) => name);
};

test("takes two Macs for the app, and leaves the watch out", () => {
  for (const file of [
    "apps/vision/Sources/App/Shop.swift",
    "apps/vision/Sources/Model/Shop.swift",
    "apps/vision/Widgets/Shop.swift",
    "apps/vision/UITests/stand-in-shop.mjs",
    "apps/vision/push/samples/shop.json",
    "packages/vision-timeline/src/index.ts",
  ])
    assert.deepEqual(
      macsFor(["apps/vision/README.md", file]),
      [PHONE, MACS],
      file,
    );
});

test("tests the watch for its own files, those it shares and what runs it", () => {
  for (const file of [
    "apps/vision/Watch/App/Shop.swift",
    "apps/vision/Watch/Tests/ShopTests.swift",
    "apps/vision/Sources/Shared/Shop.swift",
    "apps/vision/Sources/Attention/Shop.swift",
    "apps/vision/Sources/Model/ConnectClient.swift",
    "apps/vision/Sources/Shell/VoiceRecorder.swift",
    "apps/vision/project.yml",
    "apps/vision/Scripts/test.mjs",
    "apps/vision/Scripts/parts.mjs",
    ".github/workflows/fork-ci.yml",
    ".github/actions/test-vision/action.yml",
  ])
    assert.deepEqual(macsFor([file]), [PHONE, WITH_WATCH], file);
});

test("takes one for scripts the tests go without, and none for what Linux checks", () => {
  const script = "apps/vision/Scripts/check.mjs";
  assert.deepEqual(macsFor([script, "apps/vision/README.md"]), ["Scripts"]);
  assert.deepEqual(macsFor(["apps/vision/README.md"]), []);
  assert.deepEqual(macsFor(["apps/vision/docs/concepts/canvas.js"]), []);
  assert.deepEqual(macsFor(["apps/vision/push/src/apns.ts"]), []);
  assert.deepEqual(macsFor([".github/workflows/fork-reviews.yml"]), []);
});

test("takes none for a draft, and all if it can't tell what changed", () => {
  const files = ["apps/vision/Sources/App/Shop.swift"];
  assert.deepEqual(macsFor(files, { isDraft: true }), []);
  assert.deepEqual(macsFor([], { isDraft: true }), []);
  assert.deepEqual(macsFor([]), [PHONE, WITH_WATCH]);
  const event = "workflow_dispatch";
  assert.deepEqual(macsFor([], { event }), [PHONE, WITH_WATCH]);
});

test("goes without the screens after a merge", () => {
  const { macs } = scopeOf({ event: "push", files: [] });
  assert.deepEqual(
    macs.map(({ name, tests }) => [name, tests]),
    [
      [PHONE, "--only BBVisionTests phone"],
      [MACS, ""],
    ],
  );
  const tested = scopeOf({ event: "push", isTested: true, files: [] });
  assert.deepEqual(tested, { runs: false, macs: [] });
});

test("knows what test.mjs loads, also by way of another script", () => {
  const loaded = loadedBy("test.mjs");
  for (const script of ["test", "attempts", "builds", "results", "runs"])
    assert.ok(loaded.has(`${script}.mjs`), script);
  assert.ok(!loaded.has("check.mjs") && !loaded.has("tree.mjs"));
  assert.deepEqual([...loadedBy("tree.mjs")], ["tree.mjs", "packages.mjs"]);
});
