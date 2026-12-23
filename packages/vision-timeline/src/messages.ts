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
import type {
  DisplayAttachments,
  DisplayNotice,
  DisplayRow,
  DisplaySegment,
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
        return thread("was interrupted");
      case "ownership-batch":
        return subject?.kind === "thread-batch"
          ? titleOf(segment(`Ownership changed for ${subject.count} threads`))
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

function noticeOf(
  row: TimelineUserConversationRow,
): { title: DisplayTitle; text: string } | null {
  if (row.initiator === "user") {
    const due = parseAutomationDueMessage(row.text);
    return due === null
      ? null
      : {
          title: titleOf(segment("Automation")),
          text: row.text.slice(due.bodyOffset),
        };
  }
  const text = row.text
    .slice(computeMutedPrefixLength(row.initiator, row.text))
    .trimStart();
  if (row.initiator === "system") {
    return {
      title: systemTitle(row.systemMessageKind, row.systemMessageSubject),
      text,
    };
  }
  if (row.senderThreadId === null) return null;
  return {
    title: titleOf(
      segment("Message from"),
      segment("Agent", { isStrong: true, threadId: row.senderThreadId }),
    ),
    text,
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
  options: { isLive: boolean; isOpen: boolean },
): DisplayRow {
  const { id, startedAt } = row;
  const attachments = displayAttachments(row.attachments);
  if (row.role === "assistant") {
    return {
      kind: "answer",
      id,
      startedAt,
      text: row.text,
      attachments,
      isLive: options.isLive,
    };
  }
  const notice = noticeOf(row);
  if (notice !== null) {
    return {
      kind: "notice",
      id,
      startedAt,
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
    id,
    startedAt,
    title: titleOf(
      segment("Sent to"),
      segment("Agent", { isStrong: true, threadId: sent.threadId }),
    ),
    text: sent.message,
    attachments: { images: [], files: [] },
    isOpen,
  };
}
