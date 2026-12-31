import type { JsonValue } from "@bb/domain";
import type { TimelineRow } from "@bb/server-contract";
import { readAutomated } from "../automated.js";
import type {
  DisplayCardItem,
  DisplayLook,
  DisplayWaking,
} from "../display.js";
import { snooze, tidy } from "./bb.js";
import { file } from "./files.js";
import { pagesOfTool } from "./pages.js";
import {
  type Arguments,
  calledTool,
  ownName,
  secret,
  textOf,
} from "./secrets.js";
import { tickets } from "./tickets.js";

const RESULT = /^#{2,4} \d+\. (.+)\n(?:\*\*)?URL:(?:\*\*)? (https?:\/\/\S+)/gmu;
const MOST_PAGES = 8;

const textsOf = (value: JsonValue | undefined) =>
  Array.isArray(value) ? value.flatMap((entry) => textOf(entry) ?? []) : [];

const LINK =
  /\[((?:[^[\]\\]|\\.)+)\]\(\s*<?https?:\/\/(?:[^\s()<>]|\([^\s()<>]*\))+>?(?:\s+"[^"]*")?\s*\)/giu;

const wordsOf = (text: string) =>
  text.replace(LINK, (_, words: string) => words.replace(/\\([[\]])/gu, "$1"));

const spokenTexts = (value: JsonValue | undefined) =>
  textsOf(value).map(wordsOf);

function devicesOf(value: JsonValue | undefined, text: string): string[] {
  const entries = Array.isArray(value) ? value : [];
  const found = entries.find(
    (entry) =>
      entry !== null &&
      typeof entry === "object" &&
      !Array.isArray(entry) &&
      wordsOf(textOf(entry.item) ?? "") === text,
  );
  return textsOf((found as Arguments | undefined)?.devices);
}

function answered(
  item: DisplayCardItem,
  messages: readonly string[],
): DisplayCardItem {
  const [lead, state] = {
    question: [`Answer to “${item.text}”: `, "answered"] as const,
    next: [`Go ahead: ${item.text}`, "sent"] as const,
    loose: [`Please take care of this: ${item.text}`, "handedBack"] as const,
  }[item.kind];
  for (const message of messages.map(wordsOf)) {
    const start = message.indexOf(lead);
    if (start < 0) continue;
    const [answer = ""] = message.slice(start + lead.length).split("\n");
    return { ...item, state, answer: state === "answered" ? answer : null };
  }
  return item;
}

function itemsOf(args: Arguments): DisplayCardItem[] {
  const blank = {
    options: [],
    recommended: null,
    images: [],
    context: [],
    devices: [],
    state: "open" as const,
    answer: null,
  };
  const questions = Array.isArray(args.questions) ? args.questions : [];
  return [
    ...questions.flatMap((question): DisplayCardItem[] => {
      if (question === null || typeof question !== "object") return [];
      if (Array.isArray(question)) return [];
      const text = textOf(question.question);
      return text === null
        ? []
        : [
            {
              ...blank,
              kind: "question",
              text: wordsOf(text),
              options: textsOf(question.options),
              recommended: textOf(question.recommended),
              images: textsOf(question.images),
              context: textsOf(question.contextImages),
            },
          ];
    }),
    ...spokenTexts(args.nextSteps).map((text): DisplayCardItem => ({
      ...blank,
      kind: "next",
      text,
    })),
    ...spokenTexts(args.looseEnds).map((text): DisplayCardItem => ({
      ...blank,
      kind: "loose",
      text,
      devices: devicesOf(args.looseEndDevices, text),
    })),
  ];
}

function decision(
  args: Arguments,
  output: string,
  later: () => Later,
): DisplayLook | null {
  const summary = textOf(args.summary);
  if (summary === null || !/^(?:Posted|Cleared)\b/u.test(output)) return null;
  const { messages, isReplaced } = later();
  const items = itemsOf(args).map((item) => answered(item, messages));
  return { kind: "decision", summary: wordsOf(summary), items, isReplaced };
}

function search(args: Arguments, output: string): DisplayLook | null {
  const query = tidy(textOf(args.query));
  const pages = [...output.matchAll(RESULT)].flatMap(
    ([, title = "", url = ""]) => {
      const plain = tidy(title.replace(/<\/?\w+>/gu, ""));
      return plain === null ? [] : [{ title: plain, url }];
    },
  );
  return query === null || pages.length === 0
    ? null
    : { kind: "search", query, pages: pages.slice(0, MOST_PAGES) };
}

const NUMBERED = /^ *(\d+)(?:→|\t)/u;

function read(args: Arguments, output: string): DisplayLook | null {
  const path = textOf(args.path) ?? textOf(args.file_path);
  if (path === null) return null;
  const from = typeof args.offset === "number" ? args.offset : 1;
  const first = NUMBERED.exec(output)?.[1];
  const text = output
    .split("\n")
    .map((line) => line.replace(NUMBERED, ""))
    .join("\n");
  return first === undefined
    ? file(path, output, Math.max(1, from))
    : file(path, text, Number(first));
}

function skill(args: Arguments, output: string): DisplayLook | null {
  const name = textOf(args.skill) ?? textOf(args.name);
  if (name === null || output.trim() === "") return null;
  return {
    kind: "file",
    path: `${name}/SKILL.md`,
    skill: name,
    about: null,
    from: 1,
    others: [],
    lines: [],
  };
}

export function lookOfTool(
  toolName: string,
  args: Arguments,
  output: string,
  later: () => Later,
): DisplayLook | null {
  const called = calledTool(toolName, args);
  if (called !== null) {
    return lookOfTool(called.name, called.args, output, later);
  }
  const name = ownName(toolName);
  switch (name) {
    case "post_decision_card":
      return decision(args, output, later);
    case "snooze_this_thread": {
      const { isAgain, woke } = later();
      return snooze(output, textOf(args.pullRequestUrl), isAgain, woke);
    }
    case "set_coordinator_status": {
      const headline = tidy(textOf(args.headline));
      return headline !== null && output.startsWith("Status updated")
        ? { kind: "status", headline }
        : null;
    }
    case "read":
    case "Read":
      return read(args, output);
    case "Skill":
      return skill(args, output);
  }
  const known = secret(name, args, output) ?? tickets(output);
  if (known !== null) return known;
  if (/search/iu.test(name)) return search(args, output);
  const addresses = [textOf(args.url) ?? [], textsOf(args.urls)].flat();
  return pagesOfTool(name, addresses, output);
}

export interface Later {
  messages: string[];
  isReplaced: boolean;
  isAgain: boolean;
  woke: DisplayWaking | null;
}

type Spoken = Extract<TimelineRow, { kind: "conversation" }>;

function waking({ text, startedAt }: Spoken): DisplayWaking {
  const known = readAutomated(text);
  const by =
    known?.sort === "snooze"
      ? "time"
      : known?.sort === "pull"
        ? "pull"
        : "message";
  const [first = ""] = known?.beside?.split("\n") ?? [];
  return {
    at: startedAt,
    by,
    what: by === "pull" ? tidy(first.replace(/^[-*•]\s+/u, "")) : null,
  };
}

function pullOf(row: TimelineRow): string | null {
  const isSnooze =
    row.kind === "work" &&
    row.workKind === "tool" &&
    ownName(row.toolName) === "snooze_this_thread";
  return isSnooze ? textOf(row.toolArgs?.pullRequestUrl) : null;
}

export function laterThan(rows: readonly TimelineRow[], seq: number): Later {
  const flat = rows.flatMap((row) =>
    row.kind === "turn" ? [row, ...(row.children ?? [])] : [row],
  );
  const later = flat.filter((row) => row.sourceSeqStart > seq);
  const next = later.findIndex(
    (row) =>
      row.kind === "work" &&
      row.workKind === "tool" &&
      ownName(row.toolName) === "post_decision_card" &&
      row.status === "completed",
  );
  const spoken = later.filter(
    (row): row is Spoken => row.kind === "conversation" && row.role === "user",
  );
  const end = later[next]?.sourceSeqStart ?? Infinity;
  const own = flat.find((row) => row.sourceSeqStart === seq && pullOf(row));
  const pull = own === undefined ? null : pullOf(own);
  const [first] = spoken;
  return {
    messages: spoken
      .filter((row) => row.sourceSeqStart < end)
      .map(({ text }) => text),
    isReplaced: next >= 0,
    isAgain:
      pull !== null &&
      flat.some((row) => row.sourceSeqStart < seq && pullOf(row) === pull),
    woke: first === undefined ? null : waking(first),
  };
}
