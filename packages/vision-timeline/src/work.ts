import {
  isBackgroundAgentTaskType,
  isBackgroundScriptTaskType,
  isSettledWorkflowAgentState,
  type ThreadTimelinePendingTodoItemStatus,
} from "@bb/domain";
import type {
  ThreadTimelineResponse,
  TimelineWorkflowWorkRow,
} from "@bb/server-contract";
import { displayBodies } from "./activity.js";
import type { JobStart, JobStarts } from "./outputs.js";
import type {
  DisplayBody,
  DisplayStep,
  DisplayWork,
  DisplayWorkItem,
} from "./display.js";

type Background = Exclude<DisplayWork["kind"], "todos" | "workflow">;

const STEP_STATUS: Record<
  ThreadTimelinePendingTodoItemStatus,
  DisplayStep["status"]
> = { pending: "pending", in_progress: "active", completed: "completed" };
const STEP_ORDER: readonly ThreadTimelinePendingTodoItemStatus[] = [
  "in_progress",
  "pending",
  "completed",
];
const NOUNS: Record<Background, string> = {
  agent: "agent",
  command: "command",
  script: "script",
  mixed: "task",
};

const TITLES: Record<Background, string> = {
  agent: "Agents",
  command: "Commands",
  script: "Scripts",
  mixed: "Tasks",
};

function counted(count: number, noun: string): string {
  return `${count} ${noun}${count === 1 ? "" : "s"}`;
}

function todos({ pendingTodos }: ThreadTimelineResponse): DisplayWork | null {
  const items = pendingTodos?.items ?? [];
  if (items.length === 0) return null;
  const done = items.filter(({ status }) => status === "completed").length;
  const steps = STEP_ORDER.flatMap((status) =>
    items
      .filter((item) => item.status === status)
      .map(({ text }) => ({ text, status: STEP_STATUS[status] })),
  );
  return {
    kind: "todos",
    title: "To-do list",
    label: `${done}/${items.length} complete`,
    progress: { done, total: items.length },
    items: [
      {
        id: "todos",
        title: null,
        detail: null,
        notes: [],
        startedAt: null,
        stopId: null,
        isCommand: false,
        outputPath: null,
        bodies: [{ kind: "steps", detail: null, explanation: null, steps }],
      },
    ],
  };
}

function agentsOf(row: TimelineWorkflowWorkRow): string | null {
  const agents = row.workflow?.agents ?? [];
  if (agents.length === 0) return null;
  const settled = agents.filter(({ state }) =>
    isSettledWorkflowAgentState(state),
  ).length;
  return `${settled}/${agents.length} agents`;
}

function workflows({
  activeWorkflows,
}: ThreadTimelineResponse): DisplayWork | null {
  const items = activeWorkflows
    .filter(({ status }) => status === "pending")
    .map((row): DisplayWorkItem => ({
      id: row.id,
      title: row.workflowName ?? row.description,
      detail: agentsOf(row),
      notes: [],
      startedAt: row.startedAt,
      stopId: null,
      isCommand: false,
      outputPath: null,
      bodies: displayBodies(row),
    }));
  const [first, ...others] = items;
  if (first === undefined) return null;
  return {
    kind: "workflow",
    title: others.length === 0 ? "Workflow" : "Workflows",
    label:
      others.length === 0
        ? [first.title, first.detail].filter((part) => part !== null).join(" ")
        : counted(items.length, "workflow"),
    progress: null,
    items,
  };
}

function backgroundKind(row: TimelineWorkflowWorkRow): Background {
  if (isBackgroundAgentTaskType(row.taskType)) return "agent";
  return isBackgroundScriptTaskType(row.taskType) ? "script" : "command";
}

function scriptNotes({ script }: TimelineWorkflowWorkRow): string[] {
  if (script === null) return [];
  const notes = [
    script.currentCall === null ? null : `Waiting for ${script.currentCall}`,
    script.lastNotice === null ? null : `Said ${script.lastNotice}`,
  ].filter((note) => note !== null);
  return notes;
}

function backgroundItem(
  row: TimelineWorkflowWorkRow,
  start: JobStart | null,
): DisplayWorkItem {
  const output = row.script?.outputTail ?? null;
  const bodies: DisplayBody[] =
    output === null ? [] : [{ kind: "code", text: output }];
  return {
    id: row.id,
    title: row.description,
    detail: backgroundKind(row) === "agent" ? row.model : null,
    notes: scriptNotes(row),
    startedAt: row.script?.startedAt ?? row.startedAt,
    stopId: row.stoppable ? row.itemId : null,
    isCommand: start?.command.trim() === row.description.trim(),
    outputPath: start?.outputPath ?? null,
    bodies,
  };
}

function background(
  rows: TimelineWorkflowWorkRow[],
  starts: Pick<JobStarts, "startOf">,
): DisplayWork | null {
  const [kind, ...others] = new Set(rows.map(backgroundKind));
  if (kind === undefined) return null;
  const shared = others.length === 0 ? kind : "mixed";
  return {
    kind: shared,
    title: TITLES[shared],
    label: counted(rows.length, NOUNS[shared]),
    progress: null,
    items: rows.map((row) => backgroundItem(row, starts.startOf(row.id))),
  };
}

export function describeWork(
  timeline: ThreadTimelineResponse,
  starts: Pick<JobStarts, "startOf">,
): DisplayWork[] {
  const isAgent = (row: TimelineWorkflowWorkRow) =>
    backgroundKind(row) === "agent";
  const rows = timeline.activeBackgroundCommands;
  return [
    todos(timeline),
    workflows(timeline),
    background(
      rows.filter((row) => !isAgent(row)),
      starts,
    ),
    background(rows.filter(isAgent), starts),
  ].filter((work) => work !== null);
}
