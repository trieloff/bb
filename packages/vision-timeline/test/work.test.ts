import { describe, expect, it } from "vitest";
import type {
  ThreadTimelineResponse,
  TimelineCommandWorkRow,
  TimelineRow,
  TimelineWorkflowWorkRow,
} from "@bb/server-contract";
import { JobStarts } from "../src/outputs.js";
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
  return describeWork(
    {
      activeWorkflows: [],
      activeBackgroundCommands: [],
      pendingTodos: null,
      ...rest,
    } as ThreadTimelineResponse,
    new JobStarts(),
  );
}

const NOTE = "Command running in background with ID: b1. Output is being";

function began(
  from: number,
  to: number,
  path: string,
  rest: Partial<TimelineCommandWorkRow> = {},
): TimelineCommandWorkRow {
  return {
    id: `command-${from}`,
    threadId: "thr_demo",
    turnId: "turn",
    sourceSeqStart: from,
    sourceSeqEnd: to,
    startedAt: 1000,
    createdAt: 1000,
    kind: "work",
    workKind: "command",
    status: "completed",
    callId: `call-${from}`,
    command: "make",
    description: null,
    cwd: "",
    source: null,
    output: `${NOTE} written to: ${path}. You will be notified.\nMore`,
    exitCode: 0,
    completedAt: 1000,
    approvalStatus: null,
    activityIntents: [],
    ...rest,
  };
}

describe("JobStarts", () => {
  const job = (rest: Partial<TimelineWorkflowWorkRow> = {}) =>
    task("a", { turnId: "turn", sourceSeqStart: 7, sourceSeqEnd: 7, ...rest });
  const timeline = (maxSeq: number, ...jobs: TimelineWorkflowWorkRow[]) =>
    ({
      maxSeq,
      activeWorkflows: [],
      activeBackgroundCommands: jobs,
      pendingTodos: null,
    }) as unknown as ThreadTimelineResponse;
  const ask = (starts: JobStarts, maxSeq: number) =>
    starts.requests(timeline(maxSeq, job()));
  const found = (...rows: TimelineRow[]) => {
    const starts = new JobStarts();
    ask(starts, 9);
    starts.answer("job-start:a", rows);
    return starts.startOf("a")?.outputPath ?? null;
  };

  it("asks once for what went on as a job began", () => {
    const starts = new JobStarts();
    expect(ask(starts, 7)).toEqual([]);
    expect(ask(starts, 8)).toEqual([
      {
        rowId: "job-start:a",
        query: { turnId: "turn", sourceSeqStart: "1", sourceSeqEnd: "47" },
      },
    ]);
    expect(ask(starts, 9)).toEqual([]);
    starts.answer("job-start:a", []);
    expect(ask(starts, 10)).toEqual([]);
  });

  it("doesn't ask for agents and scripts", () => {
    const others = [
      job({ taskType: "local_agent" }),
      job({ taskType: "local_script" }),
    ];
    expect(new JobStarts().requests(timeline(9, ...others))).toEqual([]);
  });

  it("finds the file by the command that ran then", () => {
    const own = began(5, 8, "/tmp/a.b/a.output");
    expect(found(began(2, 6, "/tmp/z.output"), own)).toBe("/tmp/a.b/a.output");
    expect(found(own, began(6, 8, "", { output: "Done" }))).toBe(
      "/tmp/a.b/a.output",
    );
  });

  it("says nothing if two commands could be meant", () => {
    const rows = [began(4, 8, "/tmp/a.output"), began(5, 9, "/tmp/b.output")];
    expect(found(...rows)).toBeNull();
  });

  it("asks again while the command still runs", () => {
    const starts = new JobStarts();
    ask(starts, 8);
    starts.answer("job-start:a", [
      began(5, 5, "", { status: "pending", output: "" }),
    ]);
    expect(ask(starts, 8)).toEqual([]);
    expect(ask(starts, 9)).toHaveLength(1);
    starts.answer("job-start:a", [began(5, 9, "/tmp/a.output")]);
    expect(starts.startOf("a")?.outputPath).toBe("/tmp/a.output");
  });

  it("tries again after a while if it failed, without news of the thread", () => {
    const starts = new JobStarts();
    const delays = Array.from({ length: 6 }, () => {
      const [request] = ask(starts, 8);
      starts.answer("job-start:a", null);
      return request === undefined ? "none" : request.delayMs;
    });
    expect(delays).toEqual([undefined, 2000, 10_000, 60_000, 300_000, "none"]);
  });

  it("tells a job that is called by its command", () => {
    const called = (description: string) => {
      const starts = new JobStarts();
      const now = timeline(9, job({ description }));
      starts.requests(now);
      starts.answer("job-start:a", [began(5, 8, "/tmp/a.output")]);
      return describeWork(now, starts)[0]?.items[0];
    };
    expect(called("make")).toMatchObject({
      isCommand: true,
      outputPath: "/tmp/a.output",
    });
    expect(called("Build it")).toMatchObject({ isCommand: false });
  });
});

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
      title: "Commands",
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
      notes: [],
      bodies: [],
    });
    expect(item({ outputTail: "3 of 9" })).toMatchObject({
      notes: [],
      bodies: [{ kind: "code", text: "3 of 9" }],
    });
  });
});
