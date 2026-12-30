import type { DisplayLook } from "../display.js";
import { type Shell, subcommand } from "../shell.js";
import { tidy } from "./bb.js";

type Look<Kind extends DisplayLook["kind"]> = Extract<
  DisplayLook,
  { kind: Kind }
>;

const MOST_COMMITS = 8;
const MOST_FILES = 12;

export function callsGit(shell: Shell, ...verbs: string[]): string[][] {
  return shell.pipelines.flat().filter(([name, ...words]) => {
    return name === "git" && verbs.includes(subcommand(words)[0] ?? "");
  });
}

const COMMIT =
  /^[0-9a-f]{7,40}[ |\t]+(?:\((?:HEAD|tag:|origin\/)[^)]*\) )?(?<rest>\S.*)$/u;
const TIME =
  /^(?<time>\d{4}-\d\d-\d\d(?:[T ]\d\d:\d\d(?::\d\d)?(?: ?(?:Z|[+-]\d\d:?\d\d))?)?)[ |\t]+/u;
const AGO =
  /^(?<count>\d+) (?<unit>second|minute|hour|day|week|month|year)s?(?:, \d+ months?)? ago[ |\t]+/u;
const SECONDS: Record<string, number> = {
  second: 1,
  minute: 60,
  hour: 3600,
  day: 86_400,
  week: 604_800,
  month: 2_629_800,
  year: 31_557_600,
};
const WHOLE = /^commit [0-9a-f]{40}.*\n(?:\w+: .*\n)+\n {4}(.+)$/gmu;

function timeIn(text: string, now: number): { at: number; length: number } {
  const ago = AGO.exec(text);
  if (ago !== null) {
    const { count, unit = "" } = ago.groups ?? {};
    const past = Number(count) * (SECONDS[unit] ?? 0) * 1000;
    return { at: now - past, length: ago[0].length };
  }
  const time = TIME.exec(text);
  return {
    at: Date.parse(time?.groups?.time ?? ""),
    length: time?.[0].length ?? 0,
  };
}

export function commits(
  shell: Shell,
  output: string,
  now: number,
): Look<"commits"> | null {
  if (callsGit(shell, "log").length === 0) return null;
  const items = output.split("\n").flatMap((line) => {
    const rest = COMMIT.exec(line)?.groups?.rest;
    if (rest === undefined || !/\p{L}{2}/u.test(rest)) return [];
    const { at, length } = timeIn(rest, now);
    const subject = tidy(rest.slice(length));
    return subject === null
      ? []
      : [{ subject, at: Number.isNaN(at) ? null : at }];
  });
  const known =
    items.length > 0
      ? items
      : [...output.matchAll(WHOLE)].flatMap(([, line = ""]) => {
          const subject = tidy(line);
          return subject === null ? [] : [{ subject, at: null }];
        });
  return known.length === 0
    ? null
    : {
        kind: "commits",
        items: known.slice(0, MOST_COMMITS),
        count: known.length,
      };
}

const BRANCH =
  /^## (?:No commits yet on )?(?<name>.+?)(?:\.\.\.\S+)?(?: \[(?<apart>[^\]]+)\])?$/mu;
const ENTRY = /^(?<state>[ MADRCTU?]{2}) (?=\S)/gmu;

export function workingCopy(
  shell: Shell,
  output: string,
  isAlone: boolean,
  folder: string | null,
): Look<"copy"> | null {
  if (callsGit(shell, "status").length === 0) return null;
  const branch =
    BRANCH.exec(output)?.groups ??
    /^On branch (?<name>\S+)$/mu.exec(output)?.groups;
  const states = [...output.matchAll(ENTRY)].map(
    ({ groups }) => groups?.state ?? "",
  );
  const isClean = isAlone && output.trim() === "";
  const isLong = output.includes("nothing to commit");
  if (states.length === 0 && branch === undefined && !isClean && !isLong) {
    return null;
  }
  const long = (word: string) =>
    [...output.matchAll(new RegExp(`^\\t${word}: `, "gmu"))].length;
  const count = (pattern: RegExp) =>
    states.filter((state) => pattern.test(state)).length;
  const apart = (word: string) =>
    Number(
      new RegExp(`${word} (\\d+)`, "u").exec(branch?.apart ?? "")?.[1] ?? 0,
    );
  const conflicts = count(/U|^AA$|^DD$/u);
  const added = count(/^\?\?$|^A[^AU]$/u);
  const deleted = count(/^(?:D[^DU]|[^DU]D)$/u);
  return {
    kind: "copy",
    branch: branch?.name ?? null,
    ahead: apart("ahead"),
    behind: apart("behind"),
    changed: states.length - conflicts - added - deleted + long("modified"),
    added: added + long("new file"),
    deleted: deleted + long("deleted"),
    conflicts,
    folder,
  };
}

const STAT =
  /^ (?<path>\S.*?) +\| +(?:(?<count>\d+)(?: (?<marks>[+-]+))?|Bin .*)$/gmu;
const NUMBERS = /^(?<added>\d+)\t(?<removed>\d+)\t(?<path>\S.*)$/gmu;

interface ChangedFile {
  path: string;
  added: number;
  removed: number;
}

function filesInDiff(output: string): ChangedFile[] {
  const files: ChangedFile[] = [];
  let file: ChangedFile | undefined;
  let isInside = false;
  for (const line of output.split("\n")) {
    const path = /^diff --(?:git a\/.* b\/|cc )(.+)$/u.exec(line)?.[1];
    if (path !== undefined) {
      file = { path, added: 0, removed: 0 };
      files.push(file);
      isInside = false;
    } else if (line.startsWith("@@")) {
      isInside = true;
    } else if (file !== undefined && isInside) {
      if (line.startsWith("+")) file.added += 1;
      if (line.startsWith("-")) file.removed += 1;
    }
  }
  return files;
}

function filesInStat(output: string): ChangedFile[] {
  const numbers = [...output.matchAll(NUMBERS)].map(({ groups = {} }) => ({
    path: groups.path ?? "",
    added: Number(groups.added),
    removed: Number(groups.removed),
  }));
  if (numbers.length > 0) return numbers;
  return [...output.matchAll(STAT)].map(({ groups = {} }) => {
    const { path = "", marks = "" } = groups;
    const count = Number(groups.count ?? 0);
    const plus = marks.replaceAll("-", "").length;
    const added = marks === "" ? 0 : Math.round((count * plus) / marks.length);
    return { path, added, removed: count - added };
  });
}

const SUM =
  /^ (?<files>\d+) files? changed(?:, (?<added>\d+) insertions?\(\+\))?(?:, (?<removed>\d+) deletions?\(-\))?$/mu;

export function changes(shell: Shell, output: string): Look<"changes"> | null {
  const isAsked =
    callsGit(shell, "diff", "show", "log", "pull", "merge").length > 0 ||
    shell.pipelines.flat().some(([name, ...words]) => {
      return (
        name === "gh" && subcommand(words).slice(0, 2).join(" ") === "pr diff"
      );
    });
  if (!isAsked) return null;
  const whole = filesInDiff(output);
  const files = whole.length > 0 ? whole : filesInStat(output);
  const sum = whole.length > 0 ? undefined : SUM.exec(output)?.groups;
  if (files.length === 0 && sum === undefined) return null;
  const total = (side: "added" | "removed") =>
    files.reduce((all, file) => all + file[side], 0);
  return {
    kind: "changes",
    files: files.slice(0, MOST_FILES),
    count: Number(sum?.files ?? files.length),
    added: sum === undefined ? total("added") : Number(sum.added ?? 0),
    removed: sum === undefined ? total("removed") : Number(sum.removed ?? 0),
  };
}
