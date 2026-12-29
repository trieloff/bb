#!/usr/bin/env node
import { readFileSync } from "node:fs";
import { join } from "node:path";

const MAC = { name: "Mac", device: "mac" };
const VISION = { name: "Apple Vision Pro", device: "vision" };
const UNITS = [
  { name: "iPhone", device: "phone", tests: "--only BBVisionTests" },
  { name: "Apple Watch", device: "watch", tests: "--brief" },
];
const SCREENS = { name: "iPhone (screens)", device: "phone", tests: "--brief" };

const ON_LINUX = [
  /\.md$/u,
  /^apps\/vision\/push\/(?!samples\/)/u,
  /^\.github\/workflows\/fork-(reviews|nightly|testflight)\.yml$/u,
];
const SCRIPTS = "apps/vision/Scripts/";
const IMPORTS = /\bfrom "\.\/([\w.-]+)"/gu;

export function loadedBy(script, found = new Set()) {
  if (found.has(script)) return found;
  found.add(script);
  const text = readFileSync(join(import.meta.dirname, script), "utf8");
  for (const [, next] of text.matchAll(IMPORTS)) loadedBy(next, found);
  return found;
}

export function scopeOf({ event, isDraft = false, isTwin = false, files }) {
  if (event === "push")
    return isTwin
      ? { runs: false, macs: 1, builds: [], tests: [] }
      : { runs: true, macs: 1, builds: [VISION, MAC], tests: UNITS };
  const none = { runs: true, macs: 5, builds: [], tests: [] };
  if (event === "pull_request") {
    if (isDraft) return none;
    const left = files.filter(
      (file) => !ON_LINUX.some((one) => one.test(file)),
    );
    if (files.length > 0 && left.length === 0) return none;
    const runsTests = loadedBy("test.mjs");
    const isApart = (file) =>
      file.startsWith(SCRIPTS) && !runsTests.has(file.slice(SCRIPTS.length));
    if (files.length > 0 && left.every(isApart))
      return { ...none, builds: [MAC] };
  }
  return { ...none, builds: [VISION, MAC], tests: [...UNITS, SCREENS] };
}

if (import.meta.main) {
  const { EVENT, DRAFT, TWIN } = process.env;
  const scope = scopeOf({
    event: EVENT,
    isDraft: DRAFT === "true",
    isTwin: TWIN === "true",
    files: readFileSync(0, "utf8").split("\n").filter(Boolean),
  });
  for (const [name, value] of Object.entries(scope))
    console.log(`${name}=${JSON.stringify(value)}`);
}
