import type { DisplayMail, DisplayNotice, DisplayRow } from "./display.js";

const LEAST = 2;

export const mailId = (first: DisplayNotice): string => `mail:${first.id}`;

function mailOf(
  messages: DisplayNotice[],
  isOpen: (id: string) => boolean,
): DisplayRow[] {
  const [first] = messages;
  if (first === undefined || messages.length < LEAST) return messages;
  const id = mailId(first);
  const senders = messages.flatMap(({ from }) => from?.threadId ?? []);
  const mail: DisplayMail = {
    kind: "mail",
    id,
    startedAt: first.startedAt,
    count: messages.length,
    senders: [...new Set(senders)],
    isOpen: isOpen(id),
    messages: isOpen(id) ? messages : [],
  };
  return [mail];
}

export function gatherMail(
  rows: readonly DisplayRow[],
  cutoff: number | null,
  isOpen: (id: string) => boolean,
): DisplayRow[] {
  const isNew = (row: DisplayRow) => cutoff !== null && row.startedAt > cutoff;
  const gathered: DisplayRow[] = [];
  let bundle: DisplayNotice[] = [];
  for (const row of rows) {
    const isMail = row.kind === "notice" && row.from !== null;
    const [first] = bundle;
    if (!isMail || (first !== undefined && isNew(first) !== isNew(row))) {
      gathered.push(...mailOf(bundle, isOpen));
      bundle = [];
    }
    if (isMail) bundle.push(row);
    else gathered.push(row);
  }
  return [...gathered, ...mailOf(bundle, isOpen)];
}
