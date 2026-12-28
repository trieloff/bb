import {
  computeMutedPrefixLength,
  parseAutomationDueMessage,
  turnRequestLabel,
} from "@bb/client-core";
import type {
  TimelineConversationRow,
  TimelineUserConversationRow,
} from "@bb/server-contract";
import { fileNameFromPath } from "@bb/thread-view";
import { readAutomated } from "./automated.js";
import { readPlugin } from "./origins.js";
import type {
  DisplayAttachments,
  DisplayNotice,
  DisplayRow,
  DisplaySegment,
  DisplaySender,
  DisplayTitle,
  RawAttachments,
} from "./display.js";

export function segment(
  text: string,
  options: Partial<Omit<DisplaySegment, "text">> = {},
): DisplaySegment {
  return {
    text,
    isStrong: false,
    isLive: false,
    accent: null,
    threadId: null,
    ...options,
  };
}

export function titleOf(...segments: DisplaySegment[]): DisplayTitle {
  return {
    segments,
    notes: [],
    tone: "default",
    path: null,
    plain: segments.map(({ text }) => text).join(" "),
  };
}

export function displayAttachments(raw: RawAttachments): DisplayAttachments {
  if (raw === null) return { images: [], files: [] };
  return {
    images: [...raw.imageUrls, ...raw.localImagePaths],
    files: raw.localFilePaths.map((path) => {
      const detail = raw.localFileDetails.find((file) => file.path === path);
      return {
        path,
        name: detail?.name ?? fileNameFromPath(path),
        sizeBytes: detail?.sizeBytes ?? null,
      };
    }),
  };
}

export function systemTitle(
  kind: TimelineUserConversationRow["systemMessageKind"],
  subject: TimelineUserConversationRow["systemMessageSubject"],
): DisplayTitle {
  const thread = (verb: string) =>
    subject?.kind === "thread"
      ? titleOf(
          segment(subject.threadName, {
            isStrong: true,
            threadId: subject.threadId,
          }),
          segment(verb),
        )
      : null;
  const about = (): DisplayTitle | null => {
    switch (kind) {
      case "ownership-assigned":
        return thread("assigned to you");
      case "ownership-removed":
        return thread("unassigned");
      case "child-needs-attention":
        return thread("needs attention");
      case "child-completed":
        return thread("finished");
      case "child-failed":
        return thread("failed");
      case "child-interrupted":
        return thread("interrupted");
      case "ownership-batch":
        return subject?.kind === "thread-batch"
          ? titleOf(segment(`${subject.count} threads reassigned`))
          : null;
      case "child-outcome-batch":
        return subject?.kind === "thread-batch"
          ? titleOf(segment(`${subject.count} threads updated`))
          : null;
      case "tool-result-delivered":
        return subject?.kind === "tool-call"
          ? titleOf(
              segment("Delivered"),
              segment(subject.toolName, { isStrong: true }),
              segment("result"),
            )
          : null;
      case "environment-directory-updated":
        return subject?.kind === "directory"
          ? titleOf(
              segment("Continued in"),
              segment(subject.path, { isStrong: true }),
            )
          : null;
      case "unlabeled":
        return null;
    }
  };
  return about() ?? titleOf(segment("System message"));
}

const REPORTS: ReadonlySet<TimelineUserConversationRow["systemMessageKind"]> =
  new Set([
    "child-needs-attention",
    "child-completed",
    "child-failed",
    "child-interrupted",
  ]);

function reporterOf(
  { systemMessageKind, systemMessageSubject }: Message,
  title: DisplayTitle,
): DisplaySender | null {
  if (!REPORTS.has(systemMessageKind)) return null;
  if (systemMessageSubject?.kind !== "thread") return null;
  return {
    threadId: systemMessageSubject.threadId,
    name: systemMessageSubject.threadName,
    did: title.segments.at(-1)?.text ?? null,
  };
}

const REPORTED =
  /^@thread:\S+ (?:(?:completed|failed)[.:]?\s*|was interrupted (?=because))/u;
const ADVICE = /\s*Review the thread before deciding next steps\.$/u;

type Message = Pick<
  TimelineUserConversationRow,
  | "initiator"
  | "senderThreadId"
  | "systemMessageKind"
  | "systemMessageSubject"
  | "text"
>;

type Reading = Pick<
  DisplayNotice,
  "automationId" | "beside" | "from" | "sort" | "text" | "title"
>;

export function leadOf(row: Pick<Message, "initiator" | "text">): string {
  const length =
    row.initiator === "user"
      ? (parseAutomationDueMessage(row.text)?.bodyOffset ?? 0)
      : computeMutedPrefixLength(row.initiator, row.text);
  return row.text.slice(0, length);
}

export function readNotice(
  row: Message,
  plugin: string | null,
): Reading | null {
  const automationId = null;
  const beside = null;
  if (row.initiator === "user") {
    const due = parseAutomationDueMessage(row.text);
    if (due !== null) {
      return {
        sort: "automation",
        from: null,
        automationId: due.automationId,
        title: titleOf(segment("Automation")),
        text: row.text.slice(due.bodyOffset),
        beside,
      };
    }
    const automated =
      readAutomated(row.text) ??
      (plugin === null ? null : readPlugin(row.text, plugin));
    if (automated === null) return null;
    const { name, ...rest } = automated;
    const title = titleOf(segment(name));
    return { ...rest, from: null, automationId, title };
  }
  const text = row.text.slice(leadOf(row).length).trimStart();
  if (row.initiator === "system") {
    const title = systemTitle(row.systemMessageKind, row.systemMessageSubject);
    const from = reporterOf(row, title);
    return from === null
      ? { sort: "system", from, automationId, title, text, beside }
      : {
          sort: "letter",
          from,
          automationId,
          title,
          text: text.replace(REPORTED, "").replace(ADVICE, ""),
          beside,
        };
  }
  if (row.senderThreadId === null) return null;
  return {
    sort: "letter",
    from: { threadId: row.senderThreadId, name: null, did: null },
    automationId,
    title: titleOf(
      segment("Message from"),
      segment("Agent", { isStrong: true, threadId: row.senderThreadId }),
    ),
    text,
    beside,
  };
}

function isEditable(row: TimelineUserConversationRow): boolean {
  return (
    row.initiator === "user" &&
    !row.turnRequest.isGrouped &&
    row.turnRequest.kind === "message" &&
    row.turnRequest.status === "accepted" &&
    (row.attachments?.imageUrls.length ?? 0) === 0
  );
}

export function displayMessage(
  row: TimelineConversationRow,
  options: { isLive: boolean; isOpen: boolean; plugin: string | null },
): DisplayRow {
  const { id, messageSeq, startedAt } = row;
  const attachments = displayAttachments(row.attachments);
  if (row.role === "assistant") {
    return {
      kind: "answer",
      id,
      startedAt,
      messageSeq,
      seqEnd: row.sourceSeqEnd,
      text: row.text,
      threads: [],
      attachments,
      isLive: options.isLive,
    };
  }
  const notice = readNotice(row, options.plugin);
  if (notice !== null) {
    return {
      kind: "notice",
      id,
      startedAt,
      messageSeq,
      attachments,
      isOpen: options.isOpen,
      ...notice,
    };
  }
  return {
    kind: "user",
    id,
    startedAt,
    seq: row.sourceSeqStart,
    messageSeq,
    text: row.text,
    mentions: row.mentions.map(({ start, end, resource }) => ({
      start,
      end,
      label: resource.label,
    })),
    attachments,
    label: turnRequestLabel(row.turnRequest),
    isPending: row.turnRequest.status === "pending",
    isEditable: isEditable(row),
  };
}

export function sentMessage(
  id: string,
  startedAt: number,
  sent: { message: string; threadId: string },
  isOpen: boolean,
): DisplayNotice {
  return {
    kind: "notice",
    sort: "sent",
    id,
    startedAt,
    messageSeq: null,
    from: null,
    automationId: null,
    title: titleOf(
      segment("Sent to"),
      segment("Agent", { isStrong: true, threadId: sent.threadId }),
    ),
    text: sent.message,
    beside: null,
    attachments: { images: [], files: [] },
    isOpen,
  };
}
