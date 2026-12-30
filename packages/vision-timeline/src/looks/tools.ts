import type { JsonValue } from "@bb/domain";
import type { TimelineRow } from "@bb/server-contract";
import type { DisplayCardItem, DisplayLook } from "../display.js";
import { snooze, tidy } from "./bb.js";
import { pagesOfTool } from "./pages.js";

type Arguments = Record<string, JsonValue>;

const RESULT = /^#{2,4} \d+\. (.+)\n(?:\*\*)?URL:(?:\*\*)? (https?:\/\/\S+)/gmu;
const MOST_PAGES = 8;

const textOf = (value: JsonValue | undefined) =>
  typeof value === "string" && value.trim() !== "" ? value.trim() : null;

const textsOf = (value: JsonValue | undefined) =>
  Array.isArray(value) ? value.flatMap((entry) => textOf(entry) ?? []) : [];

export function ownName(toolName: string): string {
  return toolName.split(/__|:/u).at(-1) ?? toolName;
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
  for (const message of messages) {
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
              text,
              options: textsOf(question.options),
              recommended: textOf(question.recommended),
              images: textsOf(question.images),
            },
          ];
    }),
    ...textsOf(args.nextSteps).map((text): DisplayCardItem => ({
      ...blank,
      kind: "next",
      text,
    })),
    ...textsOf(args.looseEnds).map((text): DisplayCardItem => ({
      ...blank,
      kind: "loose",
      text,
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
  return { kind: "decision", summary, items, isReplaced };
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

export function lookOfTool(
  toolName: string,
  args: Arguments,
  output: string,
  later: () => Later,
): DisplayLook | null {
  const name = ownName(toolName);
  switch (name) {
    case "post_decision_card":
      return decision(args, output, later);
    case "snooze_this_thread":
      return snooze(output, textOf(args.pullRequestUrl));
    case "set_coordinator_status": {
      const headline = tidy(textOf(args.headline));
      return headline !== null && output.startsWith("Status updated")
        ? { kind: "status", headline }
        : null;
    }
  }
  if (/search/iu.test(name)) return search(args, output);
  const addresses = [textOf(args.url) ?? [], textsOf(args.urls)].flat();
  return pagesOfTool(name, addresses, output);
}

export interface Later {
  messages: string[];
  isReplaced: boolean;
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
  const messages = later
    .slice(0, next < 0 ? undefined : next)
    .flatMap((row) =>
      row.kind === "conversation" && row.role === "user" ? [row.text] : [],
    );
  return { messages, isReplaced: next >= 0 };
}
