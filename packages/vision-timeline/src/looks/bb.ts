import type { DisplayLook, DisplayWaking } from "../display.js";
import { eachTurn, fileText, literal, optionOf, type Shell } from "../shell.js";

const THREAD = /^thr_[a-z0-9]{10,}$/u;
const BB = /^(?:bb|\$\{?BB_CLI\}?)$/u;
const ABOUT_ANOTHER = /^--(?:parent|from|sender|source|target)/u;
const LONGEST_TEXT = 400;
const SNOOZED =
  /\bSnoozed until [^\n(]{3,60}\((\d{4}-\d\d-\d\dT[\d:.]+Z)\)(?:[^\n]*? when (https:\/\/\S+) changes)?/gu;
const STARTED = [
  /^Thread spawned: (thr_[a-z0-9]{10,})\b/gmu,
  /^\s*"id": "(thr_[a-z0-9]{10,})"/gmu,
  /\bID:\s+(thr_[a-z0-9]{10,})\b/gu,
  /^(thr_[a-z0-9]{10,})(?: \w+)?\s*$/gmu,
];

type ThreadsLook = Extract<DisplayLook, { kind: "threads" }>;

const DID: Record<string, ThreadsLook["did"]> = {
  spawn: "started",
  create: "started",
  tell: "told",
  message: "told",
  archive: "archived",
  stop: "stopped",
  wait: "waited",
  show: "read",
  status: "read",
  get: "read",
  log: "read",
  messages: "read",
  history: "read",
  output: "read",
};

const CONFIRMED: Partial<Record<ThreadsLook["did"], RegExp>> = {
  told: /\bThread (thr_[a-z0-9]{10,}) (?:steered|messaged|message queued|queued|updated|started|notified)/gu,
  archived: /\bThread (thr_[a-z0-9]{10,}) archived/gu,
  stopped: /\bThread (thr_[a-z0-9]{10,}) (?:stopped|stopping|interrupted)/gu,
};

export function tidy(text: string | null): string | null {
  const plain = text?.replace(/\s+/gu, " ").trim().slice(0, LONGEST_TEXT);
  return plain ? plain : null;
}

function unique<Value>(values: readonly Value[]): Value[] {
  return [...new Set(values)];
}

interface Verb {
  did: ThreadsLook["did"];
  words: string[];
}

function verbsOf(shell: Shell): Verb[] {
  const calls = shell.pipelines.flat();
  return calls
    .flatMap((words) => eachTurn(words, shell))
    .flatMap((words) => {
      const [name = "", group, verb = "", ...rest] = words;
      const did = BB.test(name) && group === "thread" ? DID[verb] : undefined;
      return did === undefined || rest.includes("--help")
        ? []
        : [{ did, words: rest }];
    });
}

function idsIn(words: readonly string[]): string[] {
  return words.filter(
    (word, place) =>
      THREAD.test(word) && !ABOUT_ANOTHER.test(words[place - 1] ?? ""),
  );
}

function startedIds(output: string, command: string): string[] {
  for (const pattern of STARTED) {
    const ids = [...output.matchAll(pattern)]
      .map(([, id = ""]) => id)
      .filter((id) => !command.includes(id));
    if (ids.length > 0) return unique(ids);
  }
  return [];
}

function said(verb: Verb, id: string, shell: Shell): string | null {
  const { words } = verb;
  if (verb.did === "started") {
    return tidy(
      literal(optionOf(words, "--prompt", "-p"), shell) ??
        fileText(words, optionOf(words, "--prompt-file"), shell),
    );
  }
  const file = optionOf(words, "--message-file");
  if (file !== null) return tidy(fileText(words, file, shell));
  const message = words[words.indexOf(id) + 1] ?? null;
  return message === null || message.startsWith("--")
    ? null
    : tidy(literal(message, shell));
}

function look(
  verb: Verb,
  ids: string[],
  verbs: readonly Verb[],
  shell: Shell,
): ThreadsLook {
  const [first = ""] = ids;
  const isOne = ids.length === 1;
  const isStart = verb.did === "started";
  const title =
    isOne && isStart
      ? tidy(literal(optionOf(verb.words, "--title"), shell))
      : null;
  const says = isStart || verb.did === "told";
  const own = isStart
    ? verb
    : (verbs.find(
        ({ did, words }) => did === verb.did && words.includes(first),
      ) ?? verb);
  return {
    kind: "threads",
    did: verb.did,
    threads: ids.map((id) => ({ id, title })),
    text: isOne && says ? said(own, first, shell) : null,
  };
}

export function started(
  shell: Shell,
  command: string,
  output: string,
): ThreadsLook | null {
  const verbs = verbsOf(shell);
  const starts = verbs.filter(({ did }) => did === "started");
  const [verb] = starts;
  if (verb === undefined) return null;
  const ids = startedIds(output, command);
  return ids.length === 0 ? null : look(verb, ids, starts, shell);
}

export function addressed(
  shell: Shell,
  output: string,
  isAlone: boolean,
): ThreadsLook | null {
  const verbs = verbsOf(shell);
  for (const did of ["told", "archived", "stopped"] as const) {
    const own = verbs.filter((verb) => verb.did === did);
    const [verb] = own;
    if (verb === undefined) continue;
    const pattern = CONFIRMED[did];
    const confirmed =
      pattern === undefined
        ? []
        : [...output.matchAll(pattern)].map(([, id = ""]) => id);
    const named = own.flatMap(({ words }) => idsIn(words).slice(0, 1));
    const ids = unique(confirmed.length > 0 ? confirmed : isAlone ? named : []);
    if (ids.length > 0) return look(verb, ids, own, shell);
  }
  return null;
}

export function visited(shell: Shell): ThreadsLook | null {
  const verbs = verbsOf(shell).filter(
    ({ did }) => did === "waited" || did === "read",
  );
  const verb = verbs.find(({ did }) => did === "waited") ?? verbs[0];
  if (verb === undefined) return null;
  const ids = unique(verbs.flatMap(({ words }) => idsIn(words).slice(0, 1)));
  return ids.length === 0 ? null : look(verb, ids, verbs, shell);
}

export function snooze(
  output: string,
  pull: string | null = null,
  isAgain = false,
  woke: DisplayWaking | null = null,
): DisplayLook | null {
  const last = [...output.matchAll(SNOOZED)].at(-1);
  const until = Date.parse(last?.[1] ?? "");
  return Number.isNaN(until)
    ? null
    : { kind: "snooze", until, pull: last?.[2] ?? pull, isAgain, woke };
}

const UNITS: Record<string, number> = {
  s: 1000,
  m: 60_000,
  h: 3_600_000,
  d: 86_400_000,
};
const DAYS = [
  "Sundays",
  "Mondays",
  "Tuesdays",
  "Wednesdays",
  "Thursdays",
  "Fridays",
  "Saturdays",
  "Sundays",
];

export function cadence(cron: string): string | null {
  const parts = cron.trim().split(/\s+/u);
  const [minute = "", hour = "", date, month, day = ""] = parts;
  if (parts.length !== 5 || date !== "*" || month !== "*") return null;
  const step = /^(?:\*|\d+(?:-59)?)\/(\d+)$/u;
  const every = (count: string, unit: string) =>
    count === "1" ? `Every ${unit}` : `Every ${count} ${unit}s`;
  const days =
    day === "*"
      ? ""
      : day === "1-5"
        ? "weekdays"
        : /^[0-7]$/u.test(day)
          ? (DAYS[Number(day)] ?? "")
          : null;
  if (days === null) return null;
  const on = days === "" ? "" : `, ${days}`;
  const minutes = step.exec(minute)?.[1];
  if (hour === "*" && minute === "*") return `Every minute${on}`;
  if (hour === "*" && minutes !== undefined) {
    return `${every(minutes, "minute")}${on}`;
  }
  if (!/^\d{1,2}$/u.test(minute)) return null;
  if (hour === "*") return `Every hour${on}`;
  const hours = step.exec(hour)?.[1];
  if (hours !== undefined) return `${every(hours, "hour")}${on}`;
  if (!/^\d{1,2}$/u.test(hour)) return null;
  const time = `${hour}:${minute.padStart(2, "0")}`;
  return days === ""
    ? `Daily, ${time}`
    : `${days.slice(0, 1).toUpperCase()}${days.slice(1)}, ${time}`;
}

export function automation(
  shell: Shell,
  output: string,
  startedAt: number,
): DisplayLook | null {
  const known = shell.pipelines.flat().flatMap((words) => {
    const [name = "", group, verb, ...rest] = words;
    const isOne =
      BB.test(name) &&
      group === "automation" &&
      (verb === "create" || verb === "update") &&
      !rest.includes("--help");
    return isOne ? [{ verb, words: rest }] : [];
  });
  const [first] = known;
  if (first === undefined || known.length > 1) return null;
  const { verb, words } = first;
  const option = (...names: string[]) =>
    tidy(literal(optionOf(words, ...names), shell));
  const named = words.find((word) => /^auto_[\w-]+$/u.test(word)) ?? null;
  const id =
    named ??
    /"id": ?"(auto_[\w-]+)"/u.exec(output)?.[1] ??
    /\b(?:created|updated):? (auto_[\w-]+)/u.exec(output)?.[1] ??
    /\bauto_[\w-]+/u.exec(output)?.[0] ??
    null;
  if (id === null) return null;
  if (verb === "update" && !output.includes(id)) return null;
  const name =
    option("--name") ?? tidy(/^ *Name: +(.+)$/mu.exec(output)?.[1] ?? null);
  const cron = option("--cron");
  const zone = option("--timezone");
  const delay = /^(\d+)([smhd])$/u.exec(option("--in") ?? "");
  const at = Date.parse(option("--at") ?? "");
  const next = /"nextRunAt": ?(\d{12,})/u.exec(output)?.[1];
  const often = cron === null ? null : (cadence(cron) ?? cron);
  const hasTime = often?.includes(" at ") === true && zone !== null;
  return {
    kind: "automation",
    did: verb === "create" ? "created" : "changed",
    id,
    name,
    schedule: hasTime
      ? `${often} (${zone.split("/").at(-1)?.replaceAll("_", " ")})`
      : often,
    next:
      next !== undefined
        ? Number(next)
        : delay !== null
          ? startedAt + Number(delay[1]) * (UNITS[delay[2] ?? ""] ?? 0)
          : Number.isNaN(at)
            ? null
            : at,
  };
}
