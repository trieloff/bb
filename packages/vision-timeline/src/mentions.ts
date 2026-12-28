import type { DisplayRow } from "./display.js";

const MENTION = /@thread:(thr_[a-z0-9]{10,})\b/gu;
const CODE = /```[\s\S]*?(?:```|$)/gu;
const MOST = 12;

function mentioned(text: string): string[] {
  if (!text.includes("@thread:")) return [];
  const ids = [...text.replace(CODE, "").matchAll(MENTION)];
  return [...new Set(ids.map(([, id = ""]) => id))];
}

function shows(row: DisplayRow | undefined, id: string): boolean {
  switch (row?.kind) {
    case "answer":
      return row.threads.includes(id);
    case "mail":
      return row.messages.some((message) => shows(message, id));
    case "notice":
      return row.from?.threadId === id;
    case "run":
      return row.calls.some((call) => call.threads.includes(id));
    default:
      return false;
  }
}

export function withMentions(
  rows: readonly DisplayRow[],
  ownId: string | null,
): DisplayRow[] {
  const known: DisplayRow[] = [];
  for (const row of rows) {
    if (row.kind !== "answer" || row.isLive) {
      known.push(row);
      continue;
    }
    const before = known.at(-1);
    const threads = mentioned(row.text)
      .filter((id) => id !== ownId && !shows(before, id))
      .slice(0, MOST);
    known.push(threads.length === 0 ? row : { ...row, threads });
  }
  return known;
}
