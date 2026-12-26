import type { DisplayMail, DisplayNotice, DisplayRow } from "./display.js";

const LEAST = 2;

const LETTERS: ReadonlySet<DisplayNotice["sort"]> = new Set([
  "automation",
  "letter",
  "pull",
]);

const isLetter = (row: DisplayRow): row is DisplayNotice =>
  row.kind === "notice" && LETTERS.has(row.sort);

function mailOf(messages: DisplayNotice[]): DisplayRow[] {
  const [first] = messages;
  if (first === undefined || messages.length < LEAST) return messages;
  const { id, startedAt } = first;
  const mail: DisplayMail = {
    kind: "mail",
    id: `mail:${id}`,
    startedAt,
    messages,
  };
  return [mail];
}

export function gatherMail(
  rows: readonly DisplayRow[],
  cutoff: number | null,
): DisplayRow[] {
  const isNew = (row: DisplayRow) => cutoff !== null && row.startedAt > cutoff;
  const gathered: DisplayRow[] = [];
  let bundle: DisplayNotice[] = [];
  for (const row of rows) {
    const [first] = bundle;
    if (
      !isLetter(row) ||
      (first !== undefined && isNew(first) !== isNew(row))
    ) {
      gathered.push(...mailOf(bundle));
      bundle = [];
    }
    if (isLetter(row)) bundle.push(row);
    else gathered.push(row);
  }
  return [...gathered, ...mailOf(bundle)];
}
