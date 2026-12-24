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

const CHOICES: Record<
  PendingInteractionApprovalDecision,
  { order: number; role: DisplayChoice["role"]; label: string; plan: string }
> = {
  allow_once: {
    order: 0,
    role: "main",
    label: "Allow once",
    plan: "Approve plan",
  },
  allow_for_session: {
    order: 1,
    role: "other",
    label: "Allow for session",
    plan: "Approve plan",
  },
  deny: { order: 2, role: "deny", label: "Deny", plan: "Keep planning" },
};

const SECRETS = { pluginId: "secrets", rendererId: "secret-request" };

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
  const isPlan = payload.subject.kind === "plan";
  return [...payload.availableDecisions]
    .sort((left, right) => CHOICES[left].order - CHOICES[right].order)
    .map((decision) => ({
      id: decision,
      title: isPlan ? CHOICES[decision].plan : CHOICES[decision].label,
      role: CHOICES[decision].role,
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
        title: payload.reason ?? "Do you want to run this command?",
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
            ? "Do you want to make these changes?"
            : "Do you want to grant this permission?"),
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
    return pluginId === SECRETS.pluginId && rendererId === SECRETS.rendererId
      ? { kind: "secrets", id, isAnswered, form: interaction.payload.data }
      : { kind: "page", id };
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
