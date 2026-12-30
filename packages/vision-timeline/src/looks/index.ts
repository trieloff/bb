import type { TimelineRow } from "@bb/server-contract";
import type { DisplayLook } from "../display.js";
import { type CallRow, stateOf, wholeCommand } from "../runs.js";
import { readShell, type Shell, subcommand } from "../shell.js";
import { doing, type Sign } from "../signs.js";
import { addressed, automation, snooze, started, visited } from "./bb.js";
import { build } from "./builds.js";
import { ciRuns } from "./ci.js";
import { readFile } from "./files.js";
import { commit } from "./git.js";
import {
  changedOnGitHub,
  checks,
  folderOf,
  listed,
  seenOnGitHub,
} from "./github.js";
import { changes, commits, workingCopy } from "./history.js";
import { fetched, openedPages, readWithCurl } from "./pages.js";
import { tests } from "./tests.js";
import { laterThan, lookOfTool } from "./tools.js";
import { answer, download, packageFacts } from "./web.js";

type CommandRow = Extract<CallRow, { workKind: "command" }>;
type Reader = (shell: Shell, isAlone: boolean) => DisplayLook | null;

interface Finding {
  look: DisplayLook;
  places: number[];
}

const MOST_PARTS = 8;
const MOST_BESIDE = 3;
const PREPARES =
  /^(?:rev-parse|remote|config|branch|fetch|merge-base|ls-files|add|checkout|switch)$/u;

const SAYS_NOTHING = new Set(
  "cd echo printf true : pwd date export set sleep test [ [[ rm mkdir source . wait exit local".split(
    " ",
  ),
);
const AFTER_DOWNLOADS = new Set(
  "ls file wc shasum sha256sum tar unzip ditto xattr chmod mv".split(" "),
);
const NEEDS_THE_REST = new Set([
  "answer",
  "build",
  "changes",
  "commits",
  "copy",
  "download",
]);

function speaksForAll(look: DisplayLook): boolean {
  switch (look.kind) {
    case "results":
      return look.of !== "runs";
    case "build":
      return look.isFailed || look.of === "build";
    default:
      return false;
  }
}

function doingBeside(pipeline: readonly string[][]): Sign | null {
  for (const words of pipeline) {
    const [name = "", ...rest] = words;
    const [verb = ""] = subcommand(rest);
    if (name === "git" && PREPARES.test(verb)) continue;
    const sign = doing(words);
    if (sign !== undefined) return sign;
  }
  return null;
}

function nameOf(pipeline: readonly string[][]): string {
  const words = pipeline.find((known) => doing(known) !== undefined) ?? [];
  const [name = "", ...rest] = words;
  const verbs = subcommand(rest)
    .slice(0, name === "gh" ? 2 : 1)
    .filter((word) => /^[a-z][\w:-]*$/u.test(word));
  return /^(?:gh|git|bb|npm|pnpm|cargo|swift|xcrun)$/u.test(name)
    ? [name, ...verbs].join(" ")
    : name;
}

function readers(row: CommandRow, all: Shell, isWhole: boolean): Reader[] {
  const { output } = row;
  const small: Reader[] = [
    (shell) => visited(shell),
    (shell) => seenOnGitHub(shell, output),
    (shell) => openedPages(shell) ?? readWithCurl(shell),
    (shell) => packageFacts(shell, output) ?? answer(shell, output),
    (shell) => download(shell, output),
  ];
  const whole: Reader[] = [
    (shell, isAlone) => checks(shell, output) ?? ciRuns(shell, output, isAlone),
    (shell, isAlone) =>
      listed(all, output, isAlone) && listed(shell, output, isAlone),
    (shell, isAlone) => workingCopy(shell, output, isAlone, folderOf(shell)),
    (shell) => commits(shell, output, row.startedAt),
    (shell) => changes(shell, output),
    (shell, isAlone) => build(shell, output, isAlone, false),
  ];
  return isWhole ? [...whole, ...small] : small;
}

function findings(
  shell: Shell,
  known: readonly Reader[],
  isAlone: boolean,
): Finding[] {
  const parts = shell.pipelines.map((pipeline) => ({
    ...shell,
    pipelines: [pipeline],
  }));
  return known
    .flatMap((read): Finding[] => {
      const own = parts.map((part) => read(part, isAlone));
      const look = read(shell, isAlone) ?? own.find((one) => one !== null);
      if (look === null || look === undefined) return [];
      const places = own.flatMap((one, place) => (one === null ? [] : [place]));
      return [{ look, places }];
    })
    .sort((one, other) => (one.places[0] ?? 0) - (other.places[0] ?? 0));
}

interface Beside {
  place: number;
  name: string;
  sign: Sign;
}

function observed(
  row: CommandRow,
  shell: Shell,
  isWhole: boolean,
): DisplayLook | null {
  const { pipelines } = shell;
  const isAlone =
    pipelines.filter(([words]) => words?.[0] !== "cd").length === 1;
  const found = findings(shell, readers(row, shell, isWhole), isAlone);
  const covered = new Set(found.flatMap(({ places }) => places));
  const names = new Set([...covered].map((at) => nameOf(pipelines[at] ?? [])));
  const others: Beside[] = [];
  const quiet: string[] = [];
  const [only] = found;
  for (const [place, pipeline] of pipelines.entries()) {
    if (covered.has(place)) continue;
    const first = pipeline[0]?.[0] ?? "";
    if (only?.look.kind === "download" && AFTER_DOWNLOADS.has(first)) continue;
    const sign = doingBeside(pipeline);
    const name = nameOf(pipeline);
    if (sign === null) {
      if (!SAYS_NOTHING.has(first)) quiet.push(first);
    } else if (!names.has(name)) {
      names.add(name);
      others.push({ place, name, sign });
    }
  }
  if (only === undefined) {
    const file =
      others.length === 0 && isWhole ? readFile(shell, row.output) : null;
    return (
      file ??
      (others.length <= 1 ? seenOnGitHub(shell, row.output, true) : null)
    );
  }
  const needsTheRest = found.every(({ look }) => NEEDS_THE_REST.has(look.kind));
  if (found.length === 1) {
    if (speaksForAll(only.look)) return only.look;
    if (needsTheRest && quiet.length > 0) return null;
    if (others.length === 0) return only.look;
    const saysMore = only.look.kind === "github" || only.look.kind === "page";
    if (!saysMore || others.length > MOST_BESIDE) return null;
  }
  if (needsTheRest && quiet.length > 1) return null;
  const parts = [
    ...found.map(({ look, places }) => ({
      place: places[0] ?? 0,
      part: { sign: null, name: "", look },
    })),
    ...others.map(({ place, name, sign }) => ({
      place,
      part: { sign, name, look: null },
    })),
  ].sort((one, other) => one.place - other.place);
  return {
    kind: "several",
    parts: parts.map(({ part }) => part).slice(0, MOST_PARTS),
  };
}

function failedLook(
  shell: Shell,
  output: string,
  isAlone: boolean,
): DisplayLook | null {
  const look =
    checks(shell, output) ??
    ciRuns(shell, output, isAlone) ??
    tests(shell, output);
  return look?.kind === "results" && look.failed + look.running > 0
    ? look
    : build(shell, output, isAlone, true);
}

function lookOfCommand(row: CommandRow): DisplayLook | null {
  const command = wholeCommand(row.command);
  const { state } = stateOf(row);
  if (state !== "running" && state !== "failed" && state !== "done") {
    return null;
  }
  const shell = readShell(command);
  const { output } = row;
  const isLooking = shell.pipelines.every(
    (pipeline) =>
      visited({ ...shell, pipelines: [pipeline] }) !== null ||
      doingBeside(pipeline) === null,
  );
  if (state === "running") return isLooking ? visited(shell) : null;
  const isWhole = row.outputPreview === undefined;
  const isAlone = shell.pipelines.length === 1;
  if (state === "failed") {
    return isWhole ? failedLook(shell, output, isAlone) : null;
  }
  return (
    started(shell, command, output) ??
    changedOnGitHub(shell, output) ??
    commit(shell, output) ??
    automation(shell, output, row.startedAt) ??
    addressed(shell, output, shell.pipelines.flat().length === 1) ??
    (isWhole ? tests(shell, output) : null) ??
    snooze(output) ??
    observed(row, shell, isWhole)
  );
}

export function lookOf(
  row: CallRow,
  rows: readonly TimelineRow[],
): DisplayLook | null {
  if (row.workKind === "command") return lookOfCommand(row);
  if (row.workKind === "web-fetch") {
    const { state } = stateOf(row);
    return state === "done" || state === "running"
      ? fetched(row.url, row.prompt)
      : null;
  }
  if (row.workKind !== "tool" || stateOf(row).state !== "done") return null;
  return lookOfTool(row.toolName, row.toolArgs ?? {}, row.output, () =>
    laterThan(rows, row.sourceSeqStart),
  );
}

interface Expected {
  hasLook: boolean;
  threads: string[];
}

const expected = new WeakMap<CallRow, Expected>();

export function expectedLook(row: CallRow): Expected {
  const known = expected.get(row);
  if (known !== undefined) return known;
  const look = lookOf(row, []);
  const found = {
    hasLook: look !== null,
    threads: look?.kind === "threads" ? look.threads.map(({ id }) => id) : [],
  };
  expected.set(row, found);
  return found;
}
