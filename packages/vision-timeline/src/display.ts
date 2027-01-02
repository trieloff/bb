import type { JsonValue } from "@bb/domain";
import type { TimelineTitleTone } from "@bb/thread-view";
import type {
  ThreadContextWindowUsage,
  TimelineConversationAttachments,
} from "@bb/server-contract";
import type { Sign } from "./signs.js";

export interface DisplaySegment {
  text: string;
  isStrong: boolean;
  isLive: boolean;
  accent: "muted" | "subtle" | "file" | null;
  threadId: string | null;
}

export type DisplayNote =
  | { kind: "text"; text: string; isBad: boolean }
  | { kind: "since"; startedAt: number }
  | { kind: "diff"; added: number; removed: number };

export interface DisplayTitle {
  segments: DisplaySegment[];
  notes: DisplayNote[];
  tone: TimelineTitleTone;
  path: string | null;
  plain: string;
}

export interface DisplayAttachments {
  images: string[];
  files: { path: string; name: string; sizeBytes: number | null }[];
}

export interface DisplayStep {
  text: string;
  status: "pending" | "active" | "completed" | "failed";
}

export interface DisplayAgent {
  id: number;
  label: string;
  state: string;
  detail: string | null;
}

export interface DisplayTool {
  kind: "tool";
  detail: string | null;
  name: string;
  arguments: { name: string; value: string }[];
  output: string;
  note: string | null;
}

export interface DisplaySteps {
  kind: "steps";
  detail: string | null;
  explanation: string | null;
  steps: DisplayStep[];
}

export type DisplayBody =
  | DisplayTool
  | DisplaySteps
  | {
      kind: "answers";
      items: { question: string; answer: string | null }[];
    }
  | { kind: "code"; text: string }
  | { kind: "markdown"; text: string; isQuiet: boolean }
  | {
      kind: "agents";
      detail: string | null;
      phases: { title: string; agents: DisplayAgent[] }[];
      error: string | null;
    };

export type DisplayCallBody =
  | {
      kind: "command";
      command: string;
      output: string;
      note: string | null;
    }
  | { kind: "diff"; diff: string; stderr: string | null }
  | { kind: "text"; text: string }
  | DisplayTool
  | DisplaySteps;

export interface DisplayCardItem {
  kind: "question" | "next" | "loose";
  text: string;
  options: string[];
  recommended: string | null;
  images: string[];
  context: string[];
  devices: string[];
  state: "open" | "answered" | "sent" | "handedBack";
  answer: string | null;
}

export interface DisplayGitHubItem {
  sort: "pull" | "issue";
  number: number;
  repo: string | null;
  title: string | null;
}

export type DisplayLook =
  | {
      kind: "threads";
      did: "started" | "told" | "archived" | "stopped" | "waited" | "read";
      threads: { id: string; title: string | null }[];
      text: string | null;
    }
  | {
      kind: "decision";
      summary: string;
      items: DisplayCardItem[];
      isReplaced: boolean;
    }
  | {
      kind: "snooze";
      until: number;
      pull: string | null;
      isAgain: boolean;
      woke: DisplayWaking | null;
    }
  | {
      kind: "github";
      did:
        | "opened"
        | "merged"
        | "queued"
        | "sent"
        | "ready"
        | "closed"
        | "commented"
        | "seen"
        | "listed";
      items: DisplayGitHubItem[];
      folder: string | null;
    }
  | {
      kind: "results";
      of: "tests" | "checks" | "runs";
      passed: number;
      failed: number;
      running: number;
      skipped: number;
      failures: string[];
    }
  | {
      kind: "commit";
      subject: string;
      files: number | null;
      added: number;
      removed: number;
      branch: string | null;
    }
  | {
      kind: "automation";
      did: "created" | "changed";
      id: string | null;
      name: string | null;
      schedule: string | null;
      next: number | null;
    }
  | { kind: "status"; headline: string }
  | {
      kind: "search";
      query: string;
      pages: { title: string; url: string }[];
    }
  | {
      kind: "page";
      did: "read" | "opened";
      pages: { url: string; title: string | null }[];
      asked: string | null;
    }
  | {
      kind: "commits";
      items: { subject: string; at: number | null }[];
      count: number;
    }
  | {
      kind: "copy";
      branch: string | null;
      ahead: number;
      behind: number;
      changed: number;
      added: number;
      deleted: number;
      conflicts: number;
      folder: string | null;
    }
  | {
      kind: "changes";
      files: {
        path: string;
        added: number;
        removed: number;
        isRough: boolean;
      }[];
      count: number;
      added: number;
      removed: number;
    }
  | {
      kind: "build";
      of: "build" | "lint" | "types";
      isFailed: boolean;
      errors: number;
      warnings: number;
      problems: { place: string; text: string }[];
    }
  | {
      kind: "file";
      path: string;
      skill: string | null;
      about: string | null;
      from: number;
      others: string[];
      lines: string[];
    }
  | {
      kind: "tickets";
      items: {
        title: string;
        customer: string | null;
        channel: string | null;
        platform: string;
        isResolved: boolean | null;
        isUrgent: boolean;
        url: string | null;
      }[];
      count: number;
    }
  | {
      kind: "secret";
      did: "read" | "saved" | "deleted";
      name: string;
      vault: string | null;
    }
  | {
      kind: "answer";
      host: string;
      path: string;
      status: number | null;
      method: string;
      fields: { name: string; value: string }[];
    }
  | { kind: "download"; name: string; host: string }
  | {
      kind: "several";
      parts: { sign: Sign | null; name: string; look: DisplayLook | null }[];
    };

export interface DisplayWaking {
  at: number;
  by: "time" | "pull" | "message";
  what: string | null;
}

export interface DisplayCallContent {
  look: DisplayLook | null;
  body: DisplayCallBody | null;
  thoughts: string[];
  requests: DisplayRequest[];
}

export type DisplayLoad = "loading" | "failed" | "more" | "loadingMore" | null;

interface DisplayBase {
  id: string;
  startedAt: number;
}

export interface DisplayUserMessage extends DisplayBase {
  kind: "user";
  seq: number;
  messageSeq: number;
  text: string;
  mentions: { start: number; end: number; label: string }[];
  attachments: DisplayAttachments;
  label: string | null;
  isPending: boolean;
  isEditable: boolean;
}

export interface DisplayAnswer extends DisplayBase {
  kind: "answer";
  messageSeq: number;
  seqEnd: number;
  text: string;
  threads: string[];
  attachments: DisplayAttachments;
  isLive: boolean;
}

export interface DisplaySender {
  threadId: string;
  name: string | null;
  did: string | null;
}

export interface DisplayNotice extends DisplayBase {
  kind: "notice";
  sort: "automation" | "letter" | "pull" | "sent" | "snooze" | "system";
  messageSeq: number | null;
  from: DisplaySender | null;
  automationId: string | null;
  title: DisplayTitle;
  text: string;
  beside: string | null;
  attachments: DisplayAttachments;
  isOpen: boolean;
}

export interface DisplayMail extends DisplayBase {
  kind: "mail";
  messages: DisplayNotice[];
}

export interface DisplayFault extends DisplayBase {
  kind: "fault";
  sort:
    | "limit"
    | "access"
    | "network"
    | "provider"
    | "refused"
    | "length"
    | "other";
  title: string;
  note: string | null;
  command: string | null;
  text: string;
  count: number;
  isSpoken: boolean;
}

export interface DisplayActivity extends DisplayBase {
  kind: "activity";
  title: DisplayTitle;
  glyph: string | null;
  tint: { light: string; dark: string } | null;
  isQuiet: boolean;
  isExpandable: boolean;
  isOpen: boolean;
  bodies: DisplayBody[];
  children: DisplayRow[];
  isGroup: boolean;
  load: DisplayLoad;
}

export interface DisplayCall {
  id: string;
  title: string;
  isCommand: boolean;
  detail: string | null;
  glyph: string;
  sign: Sign | null;
  tint: { light: string; dark: string } | null;
  state: "running" | "waiting" | "done" | "failed" | "stopped";
  note: string | null;
  startedAt: number;
  endedAt: number | null;
  added: number;
  removed: number;
  hasContent: boolean;
  hasLook: boolean;
  threads: string[];
  ports: number[];
  version: string;
}

export interface DisplayPicture {
  id: string;
  path: string;
}

export interface DisplayRun extends DisplayBase {
  kind: "run";
  isLive: boolean;
  calls: DisplayCall[];
  pictures: DisplayPicture[];
}

export interface DisplayDivider extends DisplayBase {
  kind: "divider";
}

export type DisplayRow =
  | DisplayUserMessage
  | DisplayAnswer
  | DisplayNotice
  | DisplayMail
  | DisplayFault
  | DisplayActivity
  | DisplayRun
  | DisplayDivider;

export interface DisplayWorking {
  label: string;
  details: string | null;
  startedAt: number | null;
}

export interface DisplayUpdate {
  order: string[] | null;
  rows: DisplayRow[];
  working: DisplayWorking | null;
  hasOlder: boolean;
  isNewAbove: boolean;
  work: DisplayWork[] | null;
  context: { usage: ThreadContextWindowUsage | null } | null;
  requests: DisplayRequest[];
}

export interface DisplayWorkItem {
  id: string;
  title: string | null;
  detail: string | null;
  notes: string[];
  startedAt: number | null;
  stopId: string | null;
  isCommand: boolean;
  outputPath: string | null;
  bodies: DisplayBody[];
}

export interface DisplayWork {
  kind: "todos" | "workflow" | "agent" | "command" | "script" | "mixed";
  title: string;
  label: string;
  progress: { done: number; total: number } | null;
  items: DisplayWorkItem[];
}

export interface DisplayRequest {
  rowId: string;
  delayMs?: number;
  query: Record<string, string>;
}

export interface DisplayChoice {
  id: "allow_once" | "allow_for_session" | "deny";
  resolution: string;
}

export interface DisplayQuestion {
  id: string;
  prompt: string;
  multiSelect: boolean;
  allowFreeText: boolean;
  isRequired: boolean;
  options: { value: string; label: string; description: string | null }[];
}

export type DisplayAsk =
  | {
      kind: "questions";
      id: string;
      isAnswered: boolean;
      questions: DisplayQuestion[];
    }
  | {
      kind: "approval";
      id: string;
      isAnswered: boolean;
      title: string;
      command: string | null;
      headline: string | null;
      details: string[];
      text: string | null;
      choices: DisplayChoice[];
    }
  | {
      kind: "plan";
      id: string;
      isAnswered: boolean;
      title: string;
      plan: string;
      path: string | null;
      choices: DisplayChoice[];
    }
  | {
      kind: "secrets" | "asked" | "askedByCodex";
      id: string;
      isAnswered: boolean;
      form: JsonValue;
    }
  | { kind: "page"; id: string };

export type DisplayReason =
  | "busy"
  | "starting"
  | "time"
  | "machine"
  | "person"
  | "held"
  | "problem";

export interface DisplayQueued {
  id: string;
  reason: DisplayReason;
  isWithNext: boolean;
  updatedAt: number;
  title: string;
  text: string | null;
  wait: string | null;
  cause: string | null;
  sendAt: number | null;
  isBad: boolean;
  isOwn: boolean;
  notice: DisplayNotice | null;
  attachments: number;
  canSend: boolean;
  canReschedule: boolean;
}

export type RawAttachments = TimelineConversationAttachments | null;
