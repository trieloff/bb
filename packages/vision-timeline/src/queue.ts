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
import type { DisplayQueued } from "./display.js";
import { systemTitle } from "./messages.js";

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
    return "Not sent · a newer message was sent after it";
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
        : "Waiting for turn to start";
    case "stopping":
      return "Sending when the thread stops";
    case "time":
      return sendAt === null ? "Scheduled" : `Scheduled for ${TIME}`;
    case "provisioning":
      return "Waiting for environment";
    case "host-offline":
      return `Waiting for ${waitingOn.hostName} to be ready`;
    case "interaction":
      return "Waiting for your reply";
    case "app-update":
      return "Sending after bb restarts to update";
    case "plugin":
      return held === null ? null : capitalized(held);
  }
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
  const queue = messages.map((message): DisplayQueued => {
    const isMessage =
      message.systemNotice === null && message.payload.kind === "inline";
    return {
      id: message.id,
      updatedAt: message.updatedAt,
      title: titleOf(message),
      text: message.editable ? textOf(message.content) : null,
      wait: waitOf(message, status),
      sendAt: message.sendAt,
      isBad:
        message.failureReason !== null ||
        message.waitingOn?.kind === "superseded",
      isOwn: isMessage && message.initiator === "user",
      senderThreadId: isMessage ? message.senderThreadId : null,
      attachments: countQueuedMessageAttachments(message.content),
      canSend: canSend(message),
      canReschedule: isMessage && message.editable,
    };
  });
  return JSON.stringify(queue);
}

function keptMentions(
  part: TextInput,
  start: number,
  text: string,
): PromptTextMention[] {
  let from = start;
  return part.mentions.flatMap((mention) => {
    const name = part.text.slice(mention.start, mention.end);
    const at = name === "" ? -1 : text.indexOf(name, from);
    if (at < 0) return [];
    from = at + name.length;
    return [{ ...mention, start: at, end: from }];
  });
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
  const parts = message.content.filter(isVisibleText);
  const mentions: PromptTextMention[] = [];
  for (const part of parts) {
    mentions.push(...keptMentions(part, mentions.at(-1)?.end ?? 0, text));
  }
  const place = message.content.findIndex(isVisibleText);
  const rest: PromptInput[] = message.content.filter(
    (part) => !isVisibleText(part),
  );
  if (text.trim() !== "") {
    rest.splice(Math.max(place, 0), 0, { type: "text", text, mentions });
  }
  return JSON.stringify({
    expectedUpdatedAt: message.updatedAt,
    input: rest,
  });
}
