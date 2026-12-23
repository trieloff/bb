import type { TimelineTitleTone } from "@bb/thread-view";
import type { TimelineConversationAttachments } from "@bb/server-contract";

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

export type DisplayBody =
  | {
      kind: "command";
      command: string;
      source: string | null;
      output: string;
      exitCode: number | null;
      note: string | null;
    }
  | {
      kind: "tool";
      detail: string | null;
      name: string;
      arguments: { name: string; value: string }[];
      output: string;
      note: string | null;
    }
  | { kind: "diff"; path: string; diff: string; stderr: string | null }
  | { kind: "image"; path: string | null; error: string | null }
  | {
      kind: "steps";
      detail: string | null;
      explanation: string | null;
      steps: DisplayStep[];
    }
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

export type DisplayLoad = "loading" | "failed" | "more" | "loadingMore" | null;

interface DisplayBase {
  id: string;
  startedAt: number;
}

export interface DisplayUserMessage extends DisplayBase {
  kind: "user";
  seq: number;
  text: string;
  mentions: { start: number; end: number; label: string }[];
  attachments: DisplayAttachments;
  label: string | null;
  isPending: boolean;
  isEditable: boolean;
}

export interface DisplayAnswer extends DisplayBase {
  kind: "answer";
  text: string;
  attachments: DisplayAttachments;
  isLive: boolean;
}

export interface DisplayNotice extends DisplayBase {
  kind: "notice";
  title: DisplayTitle;
  text: string;
  attachments: DisplayAttachments;
  isOpen: boolean;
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

export interface DisplayDivider extends DisplayBase {
  kind: "divider";
}

export type DisplayRow =
  | DisplayUserMessage
  | DisplayAnswer
  | DisplayNotice
  | DisplayActivity
  | DisplayDivider;

export interface DisplayUpdate {
  order: string[] | null;
  rows: DisplayRow[];
  working: { label: string; details: string | null } | null;
  hasOlder: boolean;
  requests: DisplayRequest[];
}

export interface DisplayRequest {
  rowId: string;
  query: Record<string, string>;
}

export type RawAttachments = TimelineConversationAttachments | null;
