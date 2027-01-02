import {
  assertNever,
  buildPendingInteractionApprovalResolution,
  describePendingInteractionToolUse,
  formatPendingInteractionSubjectDetailLines,
} from "@bb/core-ui";
import type {
  ApprovalPendingInteractionPayload,
  PendingInteraction,
  PendingInteractionApprovalDecision,
  PendingInteractionApprovalSubject,
} from "@bb/domain";
import {
  isApprovalPendingInteractionPayload,
  isPluginPendingInteraction,
  isUserQuestionPendingInteractionPayload,
} from "@bb/domain";
import {
  extractShellCommandFromString,
  formatShellCommandForDisplay,
} from "@bb/thread-view";
import type { DisplayAsk, DisplayChoice } from "./display.js";

const ORDER: PendingInteractionApprovalDecision[] = [
  "allow_once",
  "allow_for_session",
  "deny",
];

const FORMS = new Map<string, "secrets" | "asked" | "askedByCodex">([
  ["secrets/secret-request", "secrets"],
  ["ask-user-question/ask-user-question", "asked"],
  ["provider-codex/async-question", "askedByCodex"],
]);

type OtherSubject = Exclude<
  PendingInteractionApprovalSubject,
  { kind: "plan" }
>;
type AskContent = Pick<
  Extract<DisplayAsk, { kind: "approval" }>,
  "title" | "command" | "headline" | "details" | "text"
>;

function choicesOf(
  interaction: PendingInteraction,
  payload: ApprovalPendingInteractionPayload,
): DisplayChoice[] {
  return ORDER.filter((decision) =>
    payload.availableDecisions.includes(decision),
  ).map((decision) => ({
    id: decision,
    resolution: JSON.stringify(
      buildPendingInteractionApprovalResolution(interaction, decision),
    ),
  }));
}

function withoutBackticks(command: string): string {
  const whole = /^`([^`]+)`$/u.exec(command.trim());
  return whole?.[1] ?? command;
}

function contentOf(
  interaction: PendingInteraction,
  payload: ApprovalPendingInteractionPayload,
  subject: OtherSubject,
): AskContent {
  const nothing = { command: null, headline: null, details: [], text: null };
  switch (subject.kind) {
    case "command": {
      const command = withoutBackticks(
        extractShellCommandFromString(subject.command) ?? subject.command,
      );
      const known = [
        `Action: ${subject.command}`,
        `Action: ${command}`,
        `Command: ${subject.command}`,
      ];
      return {
        ...nothing,
        title: payload.reason ?? "Run this command?",
        command: formatShellCommandForDisplay(command),
        details: formatPendingInteractionSubjectDetailLines(interaction)
          .filter((line) => !known.includes(line))
          .map((line) => line.replace(/^Cwd: /u, "")),
      };
    }
    case "file_change":
    case "permission_grant":
      return {
        ...nothing,
        title:
          payload.reason ??
          (subject.kind === "file_change"
            ? "Change these files?"
            : "Give more access?"),
        details: formatPendingInteractionSubjectDetailLines(interaction),
      };
    case "tool_use": {
      const ask = describePendingInteractionToolUse({ ...payload, subject });
      return {
        ...nothing,
        title: ask.title,
        headline: ask.headline ?? ask.tool,
        details: ask.headline === null ? [] : [`Tool: ${ask.tool}`],
        text: ask.detail,
      };
    }
    default:
      return assertNever(subject);
  }
}

function describe(interaction: PendingInteraction): DisplayAsk {
  const { id, payload } = interaction;
  const isAnswered = interaction.status === "resolving";
  if (isUserQuestionPendingInteractionPayload(payload)) {
    return {
      kind: "questions",
      id,
      isAnswered,
      questions: payload.questions.map((question) => ({
        id: question.id,
        prompt: question.prompt,
        multiSelect: question.multiSelect,
        allowFreeText: question.allowFreeText,
        isRequired: question.required,
        options: (question.options ?? []).map((option) => ({
          value: option.value,
          label: option.label,
          description: option.description ?? null,
        })),
      })),
    };
  }
  if (isPluginPendingInteraction(interaction)) {
    const { pluginId, rendererId } = interaction.origin;
    const kind = FORMS.get(`${pluginId}/${rendererId}`);
    return kind === undefined
      ? { kind: "page", id }
      : { kind, id, isAnswered, form: interaction.payload.data };
  }
  if (!isApprovalPendingInteractionPayload(payload))
    return { kind: "page", id };
  const { subject } = payload;
  const choices = choicesOf(interaction, payload);
  if (subject.kind === "plan") {
    return {
      kind: "plan",
      id,
      isAnswered,
      title: payload.reason ?? "Ready to code?",
      plan: subject.plan,
      path: subject.planFilePath,
      choices,
    };
  }
  return {
    kind: "approval",
    id,
    isAnswered,
    choices,
    ...contentOf(interaction, payload, subject),
  };
}

export function describeRequests(json: string): string {
  const interactions = JSON.parse(json) as PendingInteraction[];
  const asks = interactions
    .filter(({ status }) => status === "pending" || status === "resolving")
    .sort(
      (left, right) =>
        left.createdAt - right.createdAt || left.id.localeCompare(right.id),
    )
    .map(describe);
  return JSON.stringify(asks);
}
