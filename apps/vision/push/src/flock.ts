import type { Registration } from "./contract.js";
import { waterOf, type Water, type Work } from "./water.js";

type DeviceKind = NonNullable<Registration["kind"]>;

export interface QueueOption {
  value: string;
  label: string;
}

export interface QueueEntry {
  id: string;
  kind: string;
  threadId: string;
  projectId: string;
  title: string;
  coordinator: { threadId: string; title: string } | null;
  since: number;
  text: string;
  devices?: string[] | null;
  short?: string | null;
  options: QueueOption[];
  recommended?: string | null;
  multiSelect: boolean;
  waiting: number;
  questions?: unknown[] | null;
}

export interface Cover {
  threadId: string;
  hue: number;
  picture: string | null;
  createdAt?: number;
  languages?: { name: string; share: number }[];
}

export interface Queue {
  entries: QueueEntry[];
  covers?: Cover[];
  held: { sendsAt: number }[];
  coordinators: { working: number };
  pulls?: { open: number; draft: number; failing: number } | null;
  issues?: number | null;
}

export interface CoordinatorLine {
  id: string;
  hours: (number | null)[];
  isWorking: boolean;
}

export interface Thing {
  id: string;
  kind: string;
  thread: string;
  project: string;
  name: string;
  coordinator?: string;
  since: number;
  what: string;
  waiting?: number;
  answer?: QueueOption;
  cover?: ThingCover;
  coordinatorCover?: ThingCover;
  things?: number;
}

export interface ThingCover {
  hue: number;
  picture?: string;
  createdAt?: number;
  languages?: Record<string, number>;
}

export interface FlockState extends Partial<Water> {
  asOf: number;
  card?: Thing;
  waiting: number;
  working: number;
  failing?: number;
  open?: number;
  draft?: number;
  issues?: number;
  lines: string;
}

const DAYS = 14;
const MOST_LINES = 100;
export const LONGEST_TEXT = 90;
export const LONGEST_NAME = 40;
const LONGEST_ANSWER = 26;

const RANKS: Readonly<Record<string, number>> = {
  stuck: 1,
  failed: 1,
  question: 2,
  secret: 2,
  approval: 2,
  plan: 2,
  ready: 3,
  loose: 4,
};
const KINDS = [
  "stuck",
  "failed",
  "question",
  "secret",
  "approval",
  "plan",
  "ready",
  "loose",
];

export const rankOf = ({ kind }: Pick<QueueEntry, "kind">) => RANKS[kind] ?? 9;

const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });
const lettersOf = (text: string) =>
  Array.from(graphemes.segment(text), ({ segment }) => segment);

export function cut(text: string, length: number): string {
  const letters = lettersOf(text);
  return letters.length > length
    ? `${letters.slice(0, length - 1).join("")}…`
    : text;
}

export const inOneLine = (text: string) =>
  text
    .split(/\s+/u)
    .filter((word) => word !== "")
    .join(" ");

export function withoutCoordinator(title: string): string {
  const short = title.replace(/\s+[Cc]oordinator$/u, "");
  return short === "" ? title : short;
}

function withoutColorCode(label: string): string {
  const rest = label.replace(/\s*\(?#[0-9A-Fa-f]{6}\b\)?/gu, "");
  return rest === "" ? label : rest;
}

const seconds = (milliseconds: number) => Math.floor(milliseconds / 1000);

const SHOWN_ON: Readonly<Record<DeviceKind, readonly string[]>> = {
  iphone: ["iphone", "watch", "car"],
  ipad: ["ipad"],
  mac: ["mac"],
  vision: ["vision"],
};

export function meantFor(queue: Queue, kind: DeviceKind | undefined): Queue {
  if (kind === undefined) return queue;
  const isMeant = ({ devices }: QueueEntry) =>
    !devices?.length ||
    devices.some((device) => SHOWN_ON[kind].includes(device));
  return { ...queue, entries: queue.entries.filter(isMeant) };
}

export function inOrder(entries: readonly QueueEntry[]): QueueEntry[] {
  return entries
    .filter(({ kind }) => kind in RANKS)
    .sort(
      (one, other) =>
        rankOf(one) - rankOf(other) ||
        other.waiting - one.waiting ||
        one.since - other.since ||
        (one.id < other.id ? -1 : one.id > other.id ? 1 : 0),
    );
}

function answerOf(entry: QueueEntry): QueueOption | undefined {
  if (entry.kind === "plan") {
    return entry.options.some(({ value }) => value === "allow")
      ? { value: "allow", label: "" }
      : undefined;
  }
  if (
    entry.kind !== "question" ||
    entry.multiSelect ||
    (entry.questions?.length ?? 0) > 1
  )
    return undefined;
  const suggested = entry.options.find(
    ({ value }) => value === entry.recommended,
  );
  if (
    !suggested ||
    lettersOf(withoutColorCode(suggested.label)).length > LONGEST_ANSWER
  )
    return undefined;
  return { value: suggested.value, label: suggested.label };
}

function thingOf(
  entry: QueueEntry,
  count: number,
  covers: readonly Cover[],
): Thing {
  const answer = answerOf(entry);
  const coverOf = (id?: string): ThingCover | undefined => {
    const cover = covers.find(({ threadId }) => threadId === id);
    if (!cover) return undefined;
    const { hue, picture, createdAt, languages } = cover;
    return {
      hue,
      ...(picture === null ? {} : { picture }),
      ...(createdAt === undefined ? {} : { createdAt: seconds(createdAt) }),
      ...(languages === undefined
        ? {}
        : {
            languages: Object.fromEntries(
              languages.map(({ name, share }) => [
                name,
                Math.round(share * 10),
              ]),
            ),
          }),
    };
  };
  const cover = coverOf(entry.threadId);
  const coordinatorCover = coverOf(entry.coordinator?.threadId);
  return {
    id: entry.id,
    kind: entry.kind,
    thread: entry.threadId,
    project: entry.projectId,
    name: cut(
      withoutCoordinator(entry.coordinator?.title ?? entry.title),
      LONGEST_NAME,
    ),
    ...(entry.coordinator ? { coordinator: entry.coordinator.threadId } : {}),
    since: seconds(entry.since),
    what: cut(inOneLine(entry.short ?? entry.text), LONGEST_TEXT),
    ...(entry.waiting > 0 ? { waiting: entry.waiting } : {}),
    ...(answer ? { answer } : {}),
    ...(cover ? { cover } : {}),
    ...(coordinatorCover ? { coordinatorCover } : {}),
    ...(count > 1 ? { things: count } : {}),
  };
}

export function markOf(id: string): number {
  let hash = 2_166_136_261;
  for (const byte of Buffer.from(id, "utf8"))
    hash = Math.imul(hash ^ byte, 16_777_619) >>> 0;
  return (hash >>> 16) ^ (hash & 0xffff);
}

export function byteOf(hours: number | null): number {
  if (hours === null) return 0;
  const exponent = Math.log10(Math.min(100, Math.max(0.1, hours)));
  return 1 + Math.round(((exponent + 1) / 3) * 254);
}

function linesOf(
  entries: readonly QueueEntry[],
  coordinators: readonly CoordinatorLine[],
): string {
  const wants = new Map<string, QueueEntry>();
  for (const entry of entries)
    for (const id of [entry.threadId, entry.coordinator?.threadId])
      if (id && !wants.has(id)) wants.set(id, entry);
  const urgency = ({ id }: CoordinatorLine) => {
    const entry = wants.get(id);
    return entry ? rankOf(entry) : 9;
  };
  const bytes = [...coordinators]
    .sort((one, other) => urgency(one) - urgency(other))
    .slice(0, MOST_LINES)
    .flatMap(({ id, hours, isWorking }) => {
      const mark = markOf(id);
      const kind = wants.get(id)?.kind;
      const state = kind ? 2 + KINDS.indexOf(kind) : isWorking ? 1 : 0;
      const days = hours.slice(-DAYS).map(byteOf);
      const before = Array.from({ length: DAYS - days.length }, () => 0);
      return [mark >> 8, mark & 255, state, ...before, ...days];
    });
  return Buffer.from(bytes).toString("base64");
}

export function flockState(
  queue: Queue,
  coordinators: readonly CoordinatorLine[],
  now: number,
  work: Work | null = null,
): FlockState {
  const entries = inOrder(queue.entries);
  const single = entries.filter(({ kind }) => kind !== "loose");
  const loose = entries.filter(({ kind }) => kind === "loose");
  const first = single[0] ?? loose[0];
  const { pulls, issues } = queue;
  return {
    asOf: seconds(now),
    ...(first
      ? {
          card: thingOf(
            first,
            single[0] ? 1 : loose.length,
            queue.covers ?? [],
          ),
        }
      : {}),
    waiting: single.length + (loose.length > 0 ? 1 : 0),
    working: queue.coordinators.working,
    ...(pulls
      ? { failing: pulls.failing, open: pulls.open, draft: pulls.draft }
      : {}),
    ...(typeof issues === "number" ? { issues } : {}),
    lines: linesOf(entries, coordinators),
    ...(work && waterOf(work, now)),
  };
}
