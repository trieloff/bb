import type { TimelineRow, TimelineWorkRow } from "@bb/server-contract";
import {
  buildTimelineRowTitle,
  extractShellCommandFromString,
  extractThinkingStatusLine,
  parseSentThreadMessage,
  type TimelineViewWorkRow,
  workRowGlyph,
  workRowPresentation,
} from "@bb/thread-view";
import type { DisplayCall, DisplayPicture } from "./display.js";
import { expectedLook } from "./looks/index.js";
import { type Sign, signOfCommand, signOfTool } from "./signs.js";

const CALL_KINDS = [
  "command",
  "extension",
  "file-change",
  "file-read",
  "image-generation",
  "image-view",
  "plan-steps",
  "search",
  "tool",
  "web-fetch",
  "web-search",
] as const;
type CallKind = (typeof CALL_KINDS)[number];

export type CallRow = Extract<TimelineWorkRow, { workKind: CallKind }>;
export type ThoughtRow = Extract<
  TimelineRow,
  { kind: "system"; systemKind: "operation" }
> & { operationKind: "reasoning"; reasoningId?: string };

const LONGEST_TITLE = 300;
const LONGEST_READ = 4000;
const COMMON_GLYPHS = new Set(["Puzzle", "Terminal", "Toolbox"]);
const ENTERS_FOLDER =
  /^\s*cd\s+(?:"[^"]*"|'[^']*'|[^\s;&|"']+)\s*(?:&&|;|\n)\s*(?=\S)/u;
const VARIABLE =
  /\w+(?:\+?=(?:"(?:\\[\s\S]|[^"\\])*"|'[^']*'|`[^`]*`|\$\((?:[^()]|\([^()]*\))*\)|\\[\s\S]|[^\s;&|()"'`\\])*)/u
    .source;
const SETS_VARIABLES = new RegExp(
  "^\\s*(?:" +
    `(?:export|local|readonly|unset)(?:[ \\t]+(?:${VARIABLE}|\\w+))+` +
    `|${VARIABLE}(?:[ \\t]+${VARIABLE})*` +
    ")\\s*(?:&&|;|\\n)\\s*(?=\\S)",
  "u",
);

export function isCall(row: TimelineRow): row is CallRow {
  return (
    row.kind === "work" &&
    CALL_KINDS.some((kind) => kind === row.workKind) &&
    (row.workKind !== "command" || parseSentThreadMessage(row) === null)
  );
}

export function isThought(row: TimelineRow): row is ThoughtRow {
  return (
    row.kind === "system" &&
    row.systemKind === "operation" &&
    row.operationKind === "reasoning" &&
    row.status === "completed"
  );
}

export function wholeCommand(command: string): string {
  return extractShellCommandFromString(command) ?? command;
}

export function withoutPreparation(command: string): string {
  let rest = command.slice(0, LONGEST_READ);
  for (;;) {
    const next = rest.replace(ENTERS_FOLDER, "").replace(SETS_VARIABLES, "");
    if (next === rest) return rest;
    rest = next;
  }
}

function shortCommand(command: string): string {
  return withoutPreparation(wholeCommand(command))
    .replace(/\s+/gu, " ")
    .trim()
    .slice(0, LONGEST_TITLE);
}

function sharedPorts(command: string): number[] {
  return [...command.matchAll(/\bconnect\s+expose\s+(\d{1,5})\b/gu)].map(
    ([, port]) => Number(port),
  );
}

function toolTitle(title: string): string {
  return title
    .replace(/^(?:Ran|Running|Ran tool|Running tool) (?=mcp__)/u, "")
    .replace(/^mcp__(.+?)__/u, "$1: ");
}

function shortTitle(row: Exclude<CallRow, { workKind: "command" }>): string {
  const title = buildTimelineRowTitle(row, {
    summaryStyle: "bundle",
    workStyle: "default",
    isActiveLatestBundle: false,
  });
  const text = title.segments.map((segment) => segment.text).join(" ");
  return (row.workKind === "tool" ? toolTitle(text) : text).slice(
    0,
    LONGEST_TITLE,
  );
}

export function stateOf(row: CallRow): Pick<DisplayCall, "state" | "note"> {
  const approval = "approvalStatus" in row ? row.approvalStatus : null;
  if (approval === "waiting_for_approval") {
    return { state: "waiting", note: "Waits for you" };
  }
  if (approval === "denied") return { state: "stopped", note: "Denied" };
  const exitCode = row.workKind === "command" ? row.exitCode : null;
  if (exitCode !== null && exitCode !== 0) {
    return { state: "failed", note: `Exit ${exitCode}` };
  }
  switch (row.status) {
    case "pending":
      return { state: "running", note: null };
    case "error":
      return { state: "failed", note: "Failed" };
    case "interrupted":
      return { state: "stopped", note: "Stopped" };
    case "completed":
      return { state: "done", note: null };
  }
}

export function linesOf(
  ...parts: (string | null | undefined)[]
): string | null {
  const lines = parts.filter((part) => part?.trim());
  return lines.length === 0 ? null : lines.join("\n");
}

function detailOf(row: CallRow): string | null {
  switch (row.workKind) {
    case "file-read":
      return linesOf(row.path, row.cmd);
    case "search":
      return linesOf(row.query, row.path, row.cmd);
    case "web-search":
      return linesOf(...row.queries);
    case "web-fetch":
      return linesOf(row.url, row.prompt, row.pattern);
    case "file-change":
      return row.change.movePath ?? row.change.path;
    case "image-generation":
      return linesOf(row.error, row.prompt);
    case "command":
    case "extension":
    case "image-view":
    case "plan-steps":
    case "tool":
      return null;
  }
}

function sizeOf(row: CallRow): number {
  switch (row.workKind) {
    case "command":
      return row.command.length + row.output.length;
    case "tool":
      return row.output.length;
    case "file-change":
      return (row.change.diff?.length ?? 0) + (row.stderr?.length ?? 0);
    default:
      return 0;
  }
}

function hasContent(row: CallRow): boolean {
  switch (row.workKind) {
    case "command":
    case "file-change":
    case "tool":
    case "web-fetch":
      return true;
    case "plan-steps":
      return row.steps.length > 0;
    case "extension":
      return Boolean(row.presentation.detail?.trim());
    case "file-read":
    case "image-generation":
    case "image-view":
    case "search":
    case "web-search":
      return false;
  }
}

const MOVING = /\.(?:mp4|m4v|mov|webm|glb|stl|usdz)$/iu;

export function isMoving(source: string): boolean {
  return MOVING.test(source);
}

export function displayPicture(row: CallRow): DisplayPicture | null {
  if (row.workKind === "file-read") {
    const isShown =
      row.status === "completed" &&
      row.path.startsWith("/") &&
      isMoving(row.path);
    return isShown ? { id: row.id, path: row.path } : null;
  }
  const isPicture =
    row.workKind === "image-view" || row.workKind === "image-generation";
  return isPicture && row.path !== null ? { id: row.id, path: row.path } : null;
}

export function splitAfterPictures(
  rows: readonly (CallRow | ThoughtRow)[],
): (CallRow | ThoughtRow)[][] {
  const parts: (CallRow | ThoughtRow)[][] = [];
  let part: (CallRow | ThoughtRow)[] = [];
  let thoughts: ThoughtRow[] = [];
  let hasPicture = false;
  for (const row of rows) {
    if (!isCall(row)) {
      thoughts.push(row);
      continue;
    }
    const isPicture = displayPicture(row) !== null;
    if (hasPicture && !isPicture) {
      parts.push(part);
      part = [];
    }
    hasPicture = isPicture;
    part.push(...thoughts, row);
    thoughts = [];
  }
  return [...parts, [...part, ...thoughts]];
}

function signOf(row: CallRow, glyph: string): Sign | null {
  if (row.workKind === "command") {
    return glyph === "Zap" ? null : signOfCommand(wholeCommand(row.command));
  }
  return row.workKind === "tool" && COMMON_GLYPHS.has(glyph)
    ? signOfTool(row.toolName)
    : null;
}

export function displayCall(row: CallRow): DisplayCall {
  const view: TimelineViewWorkRow = row;
  const glyph = workRowGlyph(
    view,
    (glyph): glyph is string => glyph.length > 0,
  );
  const isEdit = row.workKind === "file-change";
  const steps =
    row.workKind === "plan-steps"
      ? row.steps.map(({ status }) => status ?? "").join()
      : "";
  return {
    id: row.id,
    title:
      row.workKind === "command" ? shortCommand(row.command) : shortTitle(row),
    isCommand: row.workKind === "command",
    detail: detailOf(row),
    glyph,
    sign: signOf(row, glyph),
    tint: workRowPresentation(view)?.tint ?? null,
    ...stateOf(row),
    startedAt: row.startedAt,
    endedAt:
      row.status !== "pending" && "completedAt" in row ? row.completedAt : null,
    added: isEdit ? row.change.diffStats.added : 0,
    removed: isEdit ? row.change.diffStats.removed : 0,
    hasContent: hasContent(row),
    ...expectedLook(row),
    ports: row.workKind === "command" ? sharedPorts(row.command) : [],
    version: [row.status, sizeOf(row), steps].join(":"),
  };
}

export function isPendingMessage(row: TimelineRow): boolean {
  return (
    row.kind === "conversation" &&
    row.role === "user" &&
    row.turnRequest.status === "pending"
  );
}

export function latestThought(rows: readonly TimelineRow[]): ThoughtRow | null {
  const last = rows.filter((row) => !isPendingMessage(row)).at(-1);
  return last !== undefined && isThought(last) ? last : null;
}

export function plainThought(text: string): string {
  return text.replace(/\*\*(?=\S)([^*\n]+)\*\*/gu, "$1");
}

export function thoughtBody(text: string, label: string | null): string | null {
  const plain = plainThought(text).trim();
  const [first = "", ...rest] = plain.split("\n");
  const body = first.trim() === label ? rest.join("\n").trim() : plain;
  return body === "" ? null : body;
}

export function thoughtLabel(detail: string | null): string | null {
  return extractThinkingStatusLine(detail ?? undefined);
}
