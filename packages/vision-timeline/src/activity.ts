import { isRowExpandable } from "@bb/client-core";
import { formatPendingInteractionUserQuestionOptionLabel } from "@bb/core-ui";
import type {
  TimelineOutputPreview,
  TimelineSystemOperationKind,
} from "@bb/server-contract";
import {
  durationToCompactString,
  type ThreadTimelineViewRow,
  type TimelineTitle,
  type TimelineTitleDecoration,
  type TimelineViewWorkRow,
  workRowGlyph,
  workRowPresentation,
} from "@bb/thread-view";
import type { DisplayBody, DisplayNote, DisplayTitle } from "./display.js";

type ActivityViewRow = Exclude<ThreadTimelineViewRow, { kind: "conversation" }>;
type WorkflowRow = Extract<TimelineViewWorkRow, { workKind: "workflow" }>;

function displayNote(decoration: TimelineTitleDecoration): DisplayNote | null {
  const text = (value: string, isBad = false): DisplayNote => ({
    kind: "text",
    text: value,
    isBad,
  });
  switch (decoration.kind) {
    case "duration":
      return decoration.completedAt === null
        ? { kind: "since", startedAt: decoration.startedAt }
        : text(
            durationToCompactString(
              decoration.completedAt - decoration.startedAt,
            ),
          );
    case "status":
      return text(
        [
          decoration.durationMs === null
            ? null
            : durationToCompactString(decoration.durationMs),
          decoration.status,
        ]
          .filter((part) => part !== null)
          .join(", "),
        decoration.status !== "interrupted",
      );
    case "summary-status": {
      const { errorCount, interruptedCount } = decoration;
      const parts = [
        errorCount > 0
          ? `${errorCount} ${errorCount === 1 ? "error" : "errors"}`
          : null,
        interruptedCount > 0 ? `${interruptedCount} interrupted` : null,
      ].filter((part) => part !== null);
      return parts.length === 0 ? null : text(parts.join(", "), errorCount > 0);
    }
    case "diff-stats":
      return decoration.added + decoration.removed === 0
        ? null
        : {
            kind: "diff",
            added: decoration.added,
            removed: decoration.removed,
          };
    case "badge":
      return text(decoration.label, decoration.tone === "destructive");
  }
}

export function displayTitle(title: TimelineTitle): DisplayTitle {
  const { action } = title;
  return {
    segments: title.segments.map((part) => ({
      text: part.text,
      isStrong: part.em,
      isLive: part.shimmer,
      accent: part.accent ?? null,
      threadId: part.link?.threadId ?? null,
    })),
    notes: title.decorations.map(displayNote).filter((note) => note !== null),
    tone: title.tone,
    path:
      action !== null && action.kind !== "open-plugin-side-chat"
        ? action.path
        : null,
    plain: title.plain,
  };
}

function operationGlyph(
  kind: TimelineSystemOperationKind,
  isRelease: boolean,
): string | null {
  switch (kind) {
    case "reasoning":
      return "Brain";
    case "parent-change":
      return isRelease ? "UserRound" : "ChildThread";
    case "thread-provisioning":
      return "Terminal";
    case "thread-interrupted":
      return "AlertCircle";
    case "compaction":
      return "Compact";
    case "context-clear":
      return "Clean";
    case "warning":
    case "deprecation":
      return "AlertTriangle";
    case "generic":
    case "provider-unhandled":
      return null;
  }
}

export function displayGlyph(row: ActivityViewRow): string | null {
  if (row.kind === "work") {
    return workRowGlyph(row, (glyph): glyph is string => glyph.length > 0);
  }
  if (row.kind !== "system" || row.systemKind !== "operation") return null;
  return operationGlyph(
    row.operationKind,
    row.operationKind === "parent-change" &&
      row.parentChange.action === "release",
  );
}

export function displayTint(
  row: ActivityViewRow,
): { light: string; dark: string } | null {
  return row.kind === "work" ? (workRowPresentation(row)?.tint ?? null) : null;
}

export function isQuiet(row: ActivityViewRow, isActiveGroup: boolean): boolean {
  if (isActiveGroup) return false;
  switch (row.kind) {
    case "system":
      return (
        row.status === "completed" &&
        !(
          row.systemKind === "operation" &&
          (row.operationKind === "warning" ||
            row.operationKind === "deprecation")
        )
      );
    case "work":
      return row.status === "completed" || row.status === "error";
    case "turn":
    case "bundle-summary":
    case "step-summary":
      return row.status === "completed";
  }
}

export function isExpandable(row: ActivityViewRow): boolean {
  return isRowExpandable(row);
}

function argumentText(value: unknown): string {
  return typeof value === "string"
    ? value
    : (JSON.stringify(value, null, 2) ?? "");
}

export type OutputState = "whole" | "loading" | "failed" | "pending";

function outputNote(
  preview: TimelineOutputPreview | undefined,
  state: OutputState,
): string | null {
  if (preview === undefined || state === "whole") return null;
  const size = `${preview.totalChars.toLocaleString("en")} characters`;
  if (preview.experimental_fullOutputAvailability === "retention-expired") {
    return `Part of ${size}. The rest is no longer kept.`;
  }
  if (preview.experimental_fullOutputAvailability === "detail-limit") {
    return `Part of ${size}. The rest is too long to show.`;
  }
  switch (state) {
    case "loading":
      return `Loading all ${size}…`;
    case "failed":
      return `Couldn’t load all ${size}.`;
    case "pending":
      return `Part of ${size}. The rest loads when this finishes.`;
  }
}

function markdown(text: string | undefined | null): DisplayBody[] {
  const isEmpty = text === undefined || text === null || text.trim() === "";
  return isEmpty ? [] : [{ kind: "markdown", text, isQuiet: true }];
}

function workflowBodies(row: WorkflowRow): DisplayBody[] {
  const detail = row.presentation?.detail ?? null;
  if (row.workflow === null) {
    return [...markdown(detail), ...markdown(row.summary ?? row.error)];
  }
  const { phases, agents } = row.workflow;
  const shown = (phaseIndex: number | null) =>
    agents
      .filter((agent) => (agent.phaseIndex ?? null) === phaseIndex)
      .map((agent) => ({
        id: agent.index,
        label: agent.label,
        state: agent.state,
        detail:
          agent.error ?? agent.lastToolSummary ?? agent.lastToolName ?? null,
      }));
  const loose = shown(null);
  return [
    {
      kind: "agents",
      detail,
      phases: [
        ...phases.map(({ index, title }) => ({ title, agents: shown(index) })),
        ...(loose.length > 0 ? [{ title: "", agents: loose }] : []),
      ],
      error: row.error,
    },
  ];
}

function workBodies(
  row: TimelineViewWorkRow,
  outputState: OutputState,
): DisplayBody[] {
  const detail = workRowPresentation(row)?.detail ?? null;
  switch (row.workKind) {
    case "command":
      return [
        {
          kind: "command",
          command: row.command,
          source: row.source,
          output: row.output,
          exitCode: row.exitCode,
          note: outputNote(row.outputPreview, outputState),
        },
      ];
    case "tool":
      return [
        {
          kind: "tool",
          detail,
          name: row.toolName,
          arguments: Object.entries(row.toolArgs ?? {}).map(
            ([name, value]) => ({
              name,
              value: argumentText(value),
            }),
          ),
          output: row.output,
          note: outputNote(row.outputPreview, outputState),
        },
      ];
    case "file-change":
      return [
        {
          kind: "diff",
          path: row.change.movePath ?? row.change.path,
          diff: row.change.diff ?? "",
          stderr: row.stderr,
        },
      ];
    case "delegation":
      return [
        ...(row.toolArgs === undefined
          ? []
          : [
              {
                kind: "tool" as const,
                detail: null,
                name: row.toolName,
                arguments: Object.entries(row.toolArgs).map(
                  ([name, value]) => ({ name, value: argumentText(value) }),
                ),
                output: "",
                note: null,
              },
            ]),
        ...(row.output.trim() === ""
          ? []
          : [{ kind: "markdown" as const, text: row.output, isQuiet: false }]),
      ];
    case "question":
      return [
        {
          kind: "answers",
          items: row.questions.map((question) => {
            const answer = row.answers?.[question.id];
            const parts = [
              ...(answer?.selected ?? []).map((value) =>
                formatPendingInteractionUserQuestionOptionLabel({
                  question,
                  value,
                }),
              ),
              ...(answer?.freeText ? [answer.freeText] : []),
            ];
            return {
              question: question.prompt,
              answer: parts.length === 0 ? null : parts.join(", "),
            };
          }),
        },
      ];
    case "plan-steps":
      return [
        {
          kind: "steps",
          detail,
          explanation: row.explanation,
          steps: row.steps.map(({ step, status }) => ({
            text: step,
            status: status ?? "pending",
          })),
        },
      ];
    case "image-generation":
      return [{ kind: "image", path: row.path, error: row.error }];
    case "image-view":
      return [{ kind: "image", path: row.path, error: null }];
    case "workflow":
      return workflowBodies(row);
    case "form":
    case "extension":
      return markdown(detail);
    case "approval":
    case "web-search":
    case "web-fetch":
    case "file-read":
    case "search":
      return [];
  }
}

export function displayBodies(
  row: ActivityViewRow,
  outputState: OutputState,
): DisplayBody[] {
  if (row.kind === "work") return workBodies(row, outputState);
  if (row.kind !== "system" || row.detail === null) return [];
  if (row.detail.trim() === "") return [];
  return row.systemKind === "operation" && row.operationKind === "reasoning"
    ? markdown(row.detail)
    : [{ kind: "code", text: row.detail }];
}
