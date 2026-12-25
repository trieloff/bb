import { describe, expect, it } from "vitest";
import type {
  ThreadTimelineResponse,
  TimelineWorkflowWorkRow,
} from "@bb/server-contract";
import { describeWork } from "../src/work.js";

function task(
  id: string,
  rest: Partial<TimelineWorkflowWorkRow> = {},
): TimelineWorkflowWorkRow {
  return {
    id,
    threadId: "thr_demo",
    turnId: null,
    sourceSeqStart: 1,
    sourceSeqEnd: 1,
    startedAt: 1000,
    createdAt: 1000,
    kind: "work",
    workKind: "workflow",
    status: "pending",
    itemId: `item-${id}`,
    taskType: "local_bash",
    workflowName: null,
    description: `Task ${id}`,
    model: "demo-model",
    taskStatus: "running",
    stoppable: true,
    workflow: null,
    usage: null,
    summary: null,
    error: null,
    script: null,
    completedAt: null,
    ...rest,
  };
}

function work(rest: Partial<ThreadTimelineResponse>) {
  return describeWork({
    activeWorkflows: [],
    activeBackgroundCommands: [],
    pendingTodos: null,
    ...rest,
  } as ThreadTimelineResponse);
}

describe("describeWork", () => {
  it("is empty while nothing goes on", () => {
    expect(work({})).toEqual([]);
    expect(
      work({
        activeWorkflows: [task("over", { status: "completed" })],
        pendingTodos: { sourceSeq: 1, updatedAt: 1, items: [] },
      }),
    ).toEqual([]);
  });

  it("puts the step being worked on first and what is done last", () => {
    const [todos] = work({
      pendingTodos: {
        sourceSeq: 1,
        updatedAt: 1,
        items: [
          { id: "a", text: "Read", status: "completed" },
          { id: "b", text: "Test", status: "pending" },
          { id: "c", text: "Write", status: "in_progress" },
        ],
      },
    });
    expect(todos).toMatchObject({ kind: "todos", label: "1/3 complete" });
    expect(todos?.items[0]?.bodies).toMatchObject([
      {
        steps: [
          { text: "Write", status: "active" },
          { text: "Test", status: "pending" },
          { text: "Read", status: "completed" },
        ],
      },
    ]);
  });

  it("names one workflow with its agents and counts several", () => {
    const agent = {
      model: "m",
      attempt: 1,
      cached: false,
      lastProgressAt: 1,
      phaseIndex: 1,
    };
    const review = task("review", {
      workflowName: "Review",
      workflow: {
        phases: [{ index: 1, title: "Read" }],
        agents: [
          { ...agent, index: 1, label: "One", state: "done" },
          { ...agent, index: 2, label: "Two", state: "running" },
        ],
      },
    });
    const [one] = work({ activeWorkflows: [review] });
    expect(one?.label).toBe("Review 1/2 agents");
    expect(one?.items[0]?.bodies).toMatchObject([
      { kind: "agents", phases: [{ title: "Read" }] },
    ]);
    const [both] = work({ activeWorkflows: [review, task("other")] });
    expect(both).toMatchObject({ title: "Workflows", label: "2 workflows" });
  });

  it("tells commands, agents and scripts apart", () => {
    const agent = task("a", { taskType: "local_agent", stoppable: false });
    const [commands] = work({ activeBackgroundCommands: [task("c")] });
    expect(commands).toMatchObject({
      kind: "command",
      title: "Background commands",
      label: "1 command",
      items: [{ detail: null, stopId: "item-c" }],
    });
    const script = task("s", { taskType: "local_script" });
    const [mixed, agents] = work({
      activeBackgroundCommands: [agent, task("c"), script],
    });
    expect(mixed).toMatchObject({ kind: "mixed", label: "2 tasks" });
    expect(agents).toMatchObject({
      kind: "agent",
      label: "1 agent",
      items: [{ detail: "demo-model", stopId: null }],
    });
  });

  it("says what a script is doing", () => {
    const script = {
      jobId: "j",
      startedAt: 500,
      currentCall: null,
      lastNotice: null,
      outputTail: null,
      outputBytes: 0,
      result: null,
    };
    const item = (rest: Partial<typeof script | { outputTail: string }>) =>
      work({
        activeBackgroundCommands: [
          task("s", {
            taskType: "local_script",
            script: { ...script, ...rest },
          }),
        ],
      })[0]?.items[0];
    expect(item({})).toMatchObject({
      startedAt: 500,
      notes: ["Nothing printed yet"],
      bodies: [],
    });
    expect(item({ outputTail: "3 of 9" })).toMatchObject({
      notes: [],
      bodies: [{ kind: "code", text: "3 of 9" }],
    });
  });
});
