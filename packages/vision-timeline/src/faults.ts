import type { TimelineRow } from "@bb/server-contract";
import type { DisplayFault, DisplayRow } from "./display.js";

type Sort = DisplayFault["sort"];
type Reading = Pick<DisplayFault, "sort" | "title" | "note" | "command">;

const LONGEST_SPOKEN = 600;
const LONGEST_TITLE = 70;

const SPOKEN =
  /^(?:(?:API )?Error: \S|You've hit your [^\n]*\blimit\b|Failed to authenticate: |Not logged in\b|Invalid API key\b|Prompt is too long\b|Credit balance is too low\b|Your workspace is out of credits\b)/u;
const REQUEST = /\s*\(?\brequest[ _]id: ?[\w:-]+\)?/giu;
const PREFIX =
  /^(?:(?:API|Unexpected|Validation) )?error: (?:The model returned the following errors: )?/iu;
const GENERIC = /^(?:Provider|System) error$/u;
const RESET = /\bresets (.+?)(?: \([^)\n]*\))?(?= · |[.\n]|$)/imu;
const COMMAND = /\brun (?:`([^`\n]+)`|(\/\w+))/iu;

const KINDS: readonly [RegExp, Sort, string][] = [
  [/\bweekly limit\b/iu, "limit", "Weekly limit reached"],
  [/\bmonthly (?:quota|\w* ?limit)\b/iu, "limit", "Monthly quota used up"],
  [
    /\bout of (?:usage )?credits\b|\bcredit balance\b|\bbilling issue\b/iu,
    "limit",
    "No credits left",
  ],
  [
    /\b(?:hit|reached|exceeded) your [\w -]*\blimit\b|\b(?:usage|rate) limit\b|\btoo many requests\b/iu,
    "limit",
    "Usage limit reached",
  ],
  [
    /\bnot logged in\b|\bfailed to authenticate\b|\binvalid api key\b|\bauthorization failed\b|\bunauthorized\b/iu,
    "access",
    "Signed out",
  ],
  [
    /\bprompt is too long\b|\bcontext window exceeded\b/iu,
    "length",
    "Thread is too long",
  ],
  [
    /\bcontent_filtered\b|\bcyber_policy\b|\bpolicy blocked\b/iu,
    "refused",
    "Request refused",
  ],
  [/\bhost daemon disconnected\b/iu, "network", "Computer disconnected"],
  [
    /\bENOTFOUND\b|\bcan't reach\b|\bcheck your internet\b/iu,
    "network",
    "No connection",
  ],
  [
    /\bECONNRESET\b|\bconnection (?:dropped|failed|reset)\b|\bstream (?:disconnected|ended|has been canceled)\b|\bstopped arriving\b|\btimed out\b|\bno response from\b/iu,
    "network",
    "Connection lost",
  ],
  [
    /\boverloaded\b|\bservice unavailable\b/iu,
    "provider",
    "Provider overloaded",
  ],
  [/\binternal (?:server )?error\b/iu, "provider", "Provider failed"],
];

const capitalized = (text: string) =>
  text.slice(0, 1).toUpperCase() + text.slice(1);

function plain(text: string): string {
  return text.replace(REQUEST, "").replace(PREFIX, "").trim();
}

function read(title: string | null, text: string): Reading {
  const whole = title === null ? text : `${title}\n${text}`;
  const command = COMMAND.exec(text);
  const reset = RESET.exec(text)?.[1] ?? null;
  const kind = KINDS.find(([pattern]) => pattern.test(whole));
  if (kind !== undefined) {
    const [, sort, name] = kind;
    return {
      sort,
      title: name,
      note: reset === null ? null : `Resets ${reset}`,
      command: command?.[1] ?? command?.[2] ?? null,
    };
  }
  const said = capitalized(plain(text));
  if (title !== null && !GENERIC.test(title)) {
    return { sort: "other", title, note: said || null, command: null };
  }
  const isShort = said.length <= LONGEST_TITLE && !said.includes("\n");
  return {
    sort: "other",
    title: isShort && said !== "" ? said.replace(/\.$/u, "") : "Error",
    note: isShort ? null : said,
    command: null,
  };
}

function wordsOf(row: TimelineRow): [string | null, string] | null {
  if (row.kind === "conversation") {
    const isSpoken =
      row.role === "assistant" &&
      row.attachments === null &&
      row.text.length <= LONGEST_SPOKEN &&
      SPOKEN.test(row.text);
    return isSpoken ? [null, row.text] : null;
  }
  if (row.kind !== "system" || row.systemKind !== "error") return null;
  return row.detail === null
    ? [null, row.title]
    : [row.title, row.detail.trim()];
}

export function faultOf(row: TimelineRow): DisplayFault | null {
  const words = wordsOf(row);
  if (words === null) return null;
  const [title, text] = words;
  return {
    kind: "fault",
    id: row.id,
    startedAt: row.startedAt,
    ...read(title, text),
    text,
    count: 1,
    isSpoken: row.kind === "conversation",
  };
}

function joined(first: DisplayFault, next: DisplayFault): DisplayFault {
  const isEcho =
    first.isSpoken && !next.isSpoken && plain(first.text) === plain(next.text);
  return {
    ...first,
    note: next.note ?? first.note,
    command: next.command ?? first.command,
    count: first.count + (isEcho ? 0 : 1),
    isSpoken: next.isSpoken,
  };
}

export function gatherFaults(rows: readonly DisplayRow[]): DisplayRow[] {
  const gathered: DisplayRow[] = [];
  for (const row of rows) {
    const last = gathered.at(-1);
    if (
      row.kind === "fault" &&
      last?.kind === "fault" &&
      last.sort === row.sort &&
      last.title === row.title
    ) {
      gathered[gathered.length - 1] = joined(last, row);
    } else {
      gathered.push(row);
    }
  }
  return gathered;
}
