#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const PHONE = { name: "iPhone", builds: "", tests: "--brief --retry phone" };
const UNITS = { ...PHONE, tests: "--only BBVisionTests phone" };
const MACS = {
  name: "Mac and Apple Vision Pro",
  ...{ builds: "mac vision", tests: "", scripts: true },
};
const WITH_WATCH = {
  ...{ ...MACS, name: "Mac, Apple Vision Pro and Apple Watch" },
  tests: "--brief --retry watch",
};
const SCRIPTS_ONLY = { ...MACS, name: "Scripts", builds: "" };

const APP = "apps/vision/";
const SCRIPTS = `${APP}Scripts/`;
const ON_LINUX = [
  /\.md$/u,
  /^apps\/vision\/docs\//u,
  /^apps\/vision\/push\/(?!samples\/)/u,
  /^\.github\/workflows\/fork-(again|reviews|nightly|testflight)\.yml$/u,
];
const HOW_IT_RUNS = [
  /^\.github\/workflows\/fork-ci\.yml$/u,
  /^\.github\/actions\/[\w-]+-vision\//u,
  /^apps\/vision\/(project\.yml$|Config\/)/u,
];
const IMPORTS = /\bfrom "\.\/([\w.-]+)"/gu;
const AS_JSON = `
  text = File.read(ARGV[0])
  known = YAML.respond_to?(:unsafe_load) ? YAML.unsafe_load(text) : YAML.load(text)
  puts JSON.generate(known)`;

export function loadedBy(script, found = new Set()) {
  if (found.has(script)) return found;
  found.add(script);
  const text = readFileSync(join(import.meta.dirname, script), "utf8");
  for (const [, next] of text.matchAll(IMPORTS)) loadedBy(next, found);
  return found;
}

function watchSources({ targets }) {
  return Object.values(targets)
    .filter(({ platform }) => platform === "watchOS")
    .flatMap(({ sources }) => sources)
    .map((source) => (typeof source === "string" ? { path: source } : source))
    .flatMap(({ path, includes }) =>
      (includes ?? [""]).map((name) => join(APP, path, name)),
    );
}

function readWatchSources() {
  const project = join(import.meta.dirname, "../project.yml");
  const args = ["-ryaml", "-rjson", "-e", AS_JSON, project];
  const known = execFileSync("ruby", args, { encoding: "utf8" });
  return watchSources(JSON.parse(known));
}

const isUnder = (file, source) =>
  file === source || file.startsWith(source.replace(/\/?$/u, "/"));

export function scopeOf({ event, isDraft = false, isTested = false, files }) {
  if (event === "push")
    return isTested
      ? { runs: false, macs: [] }
      : { runs: true, macs: [UNITS, MACS] };
  const none = { runs: true, macs: [] };
  if (event !== "pull_request" || (files.length === 0 && !isDraft))
    return { runs: true, macs: [PHONE, WITH_WATCH] };
  const left = files.filter((file) => !ON_LINUX.some((one) => one.test(file)));
  if (isDraft || left.length === 0) return none;
  const runsTests = [...loadedBy("test.mjs")].map((name) => SCRIPTS + name);
  if (left.every((one) => one.startsWith(SCRIPTS) && !runsTests.includes(one)))
    return { runs: true, macs: [SCRIPTS_ONLY] };
  const ofWatch = readWatchSources();
  const needsWatch = left.some(
    (file) =>
      runsTests.includes(file) ||
      HOW_IT_RUNS.some((one) => one.test(file)) ||
      ofWatch.some((source) => isUnder(file, source)),
  );
  return { runs: true, macs: [PHONE, needsWatch ? WITH_WATCH : MACS] };
}

if (import.meta.main) {
  const { EVENT, DRAFT, TESTED } = process.env;
  const scope = scopeOf({
    event: EVENT,
    isDraft: DRAFT === "true",
    isTested: TESTED === "true",
    files: readFileSync(0, "utf8").split("\n").filter(Boolean),
  });
  const isWhole = scope.macs.some(({ name }) => name === PHONE.name);
  for (const [name, value] of Object.entries({ ...scope, isWhole }))
    console.log(`${name}=${JSON.stringify(value)}`);
}
