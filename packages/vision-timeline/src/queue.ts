import {
  countQueuedMessageAttachments,
  formatQueuedMessagePreview,
} from "@bb/client-core";
import {
  RESTART_RESUME_RETRY_REASON,
  type PromptInput,
  type PromptTextMention,
  type ThreadQueuedMessage,
  type ThreadStatus,
} from "@bb/domain";
import { fileNameFromPath } from "@bb/thread-view";
import type {
  DisplayAttachments,
  DisplayNotice,
  DisplayQueued,
  DisplayReason,
} from "./display.js";
import { keptMentions } from "./edits.js";
import { leadOf, readNotice, systemTitle } from "./messages.js";

const TIME = "{time}";
type TextInput = Extract<PromptInput, { type: "text" }>;

function capitalized(words: string): string {
  return words.charAt(0).toUpperCase() + words.slice(1);
}

function waitOf(
  message: ThreadQueuedMessage,
  status: ThreadStatus,
): string | null {
  const { failureReason, payload, sendAt, waitingOn } = message;
  if (failureReason !== null) return failureReason;
  if (waitingOn?.kind === "superseded") {
    return "Not sent · a newer one went first";
  }
  const held =
    waitingOn?.kind === "plugin"
      ? `held by ${capitalized(waitingOn.pluginId.replaceAll("-", " "))} · ${waitingOn.reason}`
      : null;
  if (payload.kind === "retry") {
    const isResuming = payload.reason === RESTART_RESUME_RETRY_REASON;
    return [
      isResuming ? null : payload.reason,
      held,
      sendAt === null
        ? null
        : `${isResuming ? "resuming" : "retrying"} at ${TIME}`,
      `attempt ${payload.attempt}`,
    ]
      .filter((part) => part !== null)
      .join(" · ");
  }
  switch (waitingOn?.kind) {
    case undefined:
    case "thread-busy":
      return null;
    case "turn-starting":
      return status === "error"
        ? "Turn didn't start · sends on the next turn"
        : "Starting";
    case "stopping":
      return "When it stops";
    case "time":
      return sendAt === null ? "Scheduled" : TIME;
    case "provisioning":
      return "Setting up";
    case "host-offline":
      return `Waits for ${waitingOn.hostName}`;
    case "interaction":
      return "After your answer";
    case "app-update":
      return "After bb's update";
    case "plugin":
      return held === null ? null : capitalized(held);
  }
}

const REASONS: Record<
  NonNullable<ThreadQueuedMessage["waitingOn"]>["kind"],
  DisplayReason
> = {
  "app-update": "machine",
  "host-offline": "machine",
  interaction: "person",
  plugin: "held",
  provisioning: "starting",
  stopping: "starting",
  superseded: "problem",
  "thread-busy": "busy",
  time: "time",
  "turn-starting": "starting",
};

function reasonOf(message: ThreadQueuedMessage): DisplayReason {
  if (message.failureReason !== null) return "problem";
  return message.waitingOn === null ? "busy" : REASONS[message.waitingOn.kind];
}

function causeOf(
  message: ThreadQueuedMessage,
  status: ThreadStatus,
): string | null {
  const { failureReason, waitingOn } = message;
  if (failureReason !== null) return null;
  if (waitingOn?.kind === "plugin") return capitalized(waitingOn.reason);
  return waitingOn?.kind === "host-offline" || waitingOn?.kind === "app-update"
    ? waitOf(message, status)
    : null;
}

function turnOf(
  message: ThreadQueuedMessage,
  previous: ThreadQueuedMessage | undefined,
): string | null {
  if (previous?.groupWithNext === true) return "With the one above";
  if (message.waitingOn === null) return null;
  return previous !== undefined && reasonOf(previous) === "busy"
    ? "After the one above"
    : "Next";
}

function canSend({ failureReason, waitingOn }: ThreadQueuedMessage): boolean {
  if (failureReason !== null || waitingOn === null) return true;
  return ["time", "plugin", "thread-busy", "superseded"].includes(
    waitingOn.kind,
  );
}

function isVisibleText(part: PromptInput): part is TextInput {
  return part.type === "text" && part.visibility !== "agent-only";
}

function textOf(content: readonly PromptInput[]): string {
  return content
    .filter(isVisibleText)
    .map(({ text }) => text)
    .join("\n\n");
}

function unseenLead({ content, initiator }: ThreadQueuedMessage): string {
  return leadOf({ initiator, text: textOf(content) });
}

function attachmentsOf(content: readonly PromptInput[]): DisplayAttachments {
  const attachments: DisplayAttachments = { images: [], files: [] };
  for (const part of content) {
    if (part.visibility === "agent-only") continue;
    if (part.type === "image") attachments.images.push(part.url);
    if (part.type === "localImage") attachments.images.push(part.path);
    if (part.type === "localFile") {
      attachments.files.push({
        path: part.path,
        name: part.name ?? fileNameFromPath(part.path),
        sizeBytes: part.sizeBytes ?? null,
      });
    }
  }
  return attachments;
}

function noticeOf(message: ThreadQueuedMessage): DisplayNotice | null {
  if (message.payload.kind !== "inline") return null;
  const { content, createdAt, id, initiator, senderThreadId } = message;
  const reading = readNotice(
    {
      initiator,
      senderThreadId,
      systemMessageKind: message.systemNotice?.kind ?? "unlabeled",
      systemMessageSubject: message.systemNotice?.subject ?? null,
      text: textOf(content),
    },
    message.originPluginId,
  );
  if (reading === null) return null;
  return {
    kind: "notice",
    id,
    startedAt: createdAt,
    messageSeq: null,
    attachments: attachmentsOf(content),
    isOpen: false,
    ...reading,
  };
}

function titleOf(message: ThreadQueuedMessage): string {
  if (message.systemNotice !== null) {
    const { kind, subject } = message.systemNotice;
    return systemTitle(kind, subject).plain;
  }
  if (message.payload.kind === "retry") {
    return message.payload.reason === RESTART_RESUME_RETRY_REASON
      ? `Resume after ${RESTART_RESUME_RETRY_REASON}`
      : "Retry of the failed turn";
  }
  return formatQueuedMessagePreview(message.content, { truncate: false });
}

export function describeQueue(json: string, status: ThreadStatus): string {
  const messages = JSON.parse(json) as ThreadQueuedMessage[];
  const queue = messages.map((message, index): DisplayQueued => {
    const isMessage =
      message.systemNotice === null && message.payload.kind === "inline";
    const notice = noticeOf(message);
    return {
      id: message.id,
      reason: reasonOf(message),
      isWithNext: message.groupWithNext,
      updatedAt: message.updatedAt,
      title: titleOf(message),
      text: message.editable
        ? textOf(message.content).slice(unseenLead(message).length)
        : null,
      wait: waitOf(message, status) ?? turnOf(message, messages[index - 1]),
      cause: causeOf(message, status),
      sendAt: message.sendAt,
      isBad:
        message.failureReason !== null ||
        message.waitingOn?.kind === "superseded",
      isOwn: isMessage && message.initiator === "user" && notice === null,
      notice,
      attachments: countQueuedMessageAttachments(message.content),
      canSend: canSend(message),
      canReschedule: isMessage && message.editable,
    };
  });
  return JSON.stringify(queue);
}

export function editQueued(
  json: string,
  id: string,
  text: string,
): string | null {
  const message = (JSON.parse(json) as ThreadQueuedMessage[]).find(
    (candidate) => candidate.id === id,
  );
  if (message === undefined) return null;
  const written = text.trim() === "" ? "" : unseenLead(message) + text;
  const parts = message.content.filter(isVisibleText);
  const mentions: PromptTextMention[] = [];
  for (const part of parts) {
    mentions.push(...keptMentions(part, mentions.at(-1)?.end ?? 0, written));
  }
  const place = message.content.findIndex(isVisibleText);
  const rest: PromptInput[] = message.content.filter(
    (part) => !isVisibleText(part),
  );
  if (written !== "") {
    rest.splice(Math.max(place, 0), 0, {
      type: "text",
      text: written,
      mentions,
    });
  }
  return JSON.stringify({
    expectedUpdatedAt: message.updatedAt,
    input: rest,
  });
}
