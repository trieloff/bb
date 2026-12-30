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

const LONG =
  /^(?:On branch |HEAD detached |Untracked files:$|Changes (?:not staged|to be committed))/mu;
const LONG_ENTRY =
  /^\t(?<word>modified|renamed|copied|typechange|new file|deleted|both \w+|(?:added|deleted) by \w+): +(?<path>\S.*)$/gmu;
const UNTRACKED =
  /^Untracked files:\n(?: +\(.*\)\n)*(?<paths>(?:\t.+(?:\n|$))+)/mu;
const LONG_SORTS: Record<string, Sort> = {
  modified: "changed",
  renamed: "changed",
  copied: "changed",
  typechange: "changed",
  "new file": "added",
  deleted: "deleted",
};

type Sort = "changed" | "added" | "deleted" | "conflicts";

function shortSort(state: string): Sort {
  if (/U|^AA$|^DD$/u.test(state)) return "conflicts";
  if (/^\?\?$|^A/u.test(state)) return "added";
  return state.includes("D") ? "deleted" : "changed";
}

function longSorts(output: string): Sort[] {
  const files = new Map(
    [...output.matchAll(LONG_ENTRY)].map(({ groups }) => [
      groups?.path ?? "",
      LONG_SORTS[groups?.word ?? ""] ?? "conflicts",
    ]),
  );
  const untracked = UNTRACKED.exec(output)?.groups?.paths?.trim().split("\n");
  return [...files.values(), ...(untracked ?? []).map(() => "added" as const)];
}

function apartIn(output: string, short: string | undefined) {
  const [, ours, theirs] =
    /^and have (\d+) and (\d+) different commits/mu.exec(output) ?? [];
  const count = (word: string) =>
    Number(
      new RegExp(`${word} (\\d+)`, "u").exec(short ?? "")?.[1] ??
        new RegExp(`^Your branch is ${word} .* by (\\d+) commits?`, "mu").exec(
          output,
        )?.[1] ??
        0,
    );
  return {
    ahead: Number(ours ?? count("ahead")),
    behind: Number(theirs ?? count("behind")),
  };
}

function looksAtAll(shell: Shell, mayBeCut: boolean): boolean {
  return shell.pipelines.some((pipeline) => {
    const [[name, ...words] = []] = pipeline;
    const [verb, ...rest] = subcommand(words);
    return (
      name === "git" &&
      verb === "status" &&
      (mayBeCut || pipeline.slice(1).every(([filter]) => filter === "cat")) &&
      rest.every((word) => /^-(?!uno$|-untracked-files=no$)/u.test(word))
    );
  });
}

export function workingCopy(
  shell: Shell,
  output: string,
  isAlone: boolean,
  folder: string | null,
): Look<"copy"> | null {
  if (callsGit(shell, "status").length === 0) return null;
  const isLong = LONG.test(output);
  const branch =
    BRANCH.exec(output)?.groups ??
    /^On branch (?<name>\S+)$/mu.exec(output)?.groups;
  const sorts = isLong
    ? longSorts(output)
    : [...output.matchAll(ENTRY)].map(({ groups }) =>
        shortSort(groups?.state ?? ""),
      );
  const isClean =
    looksAtAll(shell, isLong) &&
    (isLong
      ? /^nothing to commit, working tree clean$/mu.test(output)
      : branch !== undefined || (isAlone && output.trim() === ""));
  if (sorts.length === 0 && !isClean) return null;
  const count = (sort: Sort) => sorts.filter((one) => one === sort).length;
  return {
    kind: "copy",
    branch: branch?.name ?? null,
    ...apartIn(output, branch?.apart),
    changed: count("changed"),
    added: count("added"),
    deleted: count("deleted"),
    conflicts: count("conflicts"),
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
  isRough: boolean;
}

function filesInDiff(output: string): ChangedFile[] {
  const files: ChangedFile[] = [];
  let file: ChangedFile | undefined;
  let isInside = false;
  for (const line of output.split("\n")) {
    const path = /^diff --(?:git a\/.* b\/|cc )(.+)$/u.exec(line)?.[1];
    if (path !== undefined) {
      file = { path, added: 0, removed: 0, isRough: false };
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
    isRough: false,
  }));
  if (numbers.length > 0) return numbers;
  return [...output.matchAll(STAT)].map(({ groups = {} }) => {
    const { path = "", marks = "" } = groups;
    const count = Number(groups.count ?? 0);
    const plus = marks.replaceAll("-", "").length;
    const added = marks === "" ? 0 : Math.round((count * plus) / marks.length);
    const isMixed = plus > 0 && plus < marks.length;
    return {
      path,
      added,
      removed: count - added,
      isRough: isMixed && marks.length < count,
    };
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
