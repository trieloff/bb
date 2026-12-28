#!/usr/bin/env node
import { spawnSync } from "node:child_process";
import path from "node:path";
import { parseArgs } from "node:util";
import { homeOf, linkPackages } from "./packages.mjs";

const REPO = path.resolve(import.meta.dirname, "../../..");
const USAGE = `usage: node Scripts/tree.mjs <branch> [base] [--at <folder>]

Makes a worktree for the branch, ready to check, build and test. A new branch begins
at the base, or where this checkout is. The packages are links to those of the
checkout that has them installed. The folder is bb-<branch> beside that checkout,
unless you name one.`;

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    at: { type: "string" },
    help: { type: "boolean", default: false },
  },
});
const [branch, base = "HEAD"] = positionals;
if (options.help || !branch || positionals.length > 2) {
  console.log(USAGE);
  process.exit(options.help ? 0 : 1);
}

const git = (args, stdio) =>
  spawnSync("git", ["-C", REPO, ...args], { stdio }).status === 0;

const home = homeOf(REPO);
const folder = path.resolve(
  options.at ?? path.join(path.dirname(home), `bb-${branch.split("/").at(-1)}`),
);
const isKnown = git(
  ["show-ref", "--verify", "--quiet", `refs/heads/${branch}`],
  "ignore",
);
if (isKnown && positionals.length > 1) {
  console.error(`${branch} is there already, so it can't begin at ${base}.`);
  process.exit(1);
}
const what = isKnown
  ? [folder, branch]
  : ["--no-track", "-b", branch, folder, base];
if (!git(["worktree", "add", ...what], "inherit")) process.exit(1);
linkPackages(home, folder);
console.log(`Ready: ${folder}`);
