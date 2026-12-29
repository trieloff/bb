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
    new Map(),
  );
}

const NOTE = "Command running in background with ID: b1. Output is being";

function began(
  from: number,
  to: number,
  path: string,
  command = "make",
): TimelineCommandWorkRow {
  return {
    id: `command-${from}`,
    threadId: "thr_demo",
    turnId: null,
    sourceSeqStart: from,
    sourceSeqEnd: to,
    startedAt: 1000,
    createdAt: 1000,
    kind: "work",
    workKind: "command",
    status: "completed",
    callId: `call-${from}`,
    command,
    description: null,
    cwd: "",
    source: null,
    output: `${NOTE} written to: ${path}. You will be notified.\nMore`,
    exitCode: 0,
    completedAt: 1000,
    approvalStatus: null,
    activityIntents: [],
  };
}

describe("JobStarts", () => {
  const job = (id: string, seq: number, description?: string) =>
    task(id, {
      sourceSeqStart: seq,
      sourceSeqEnd: seq,
      ...(description === undefined ? {} : { description }),
    });
  const paths = (
    jobs: TimelineWorkflowWorkRow[],
    rows: TimelineRow[],
    starts = new JobStarts(),
    wholeOf: (row: TimelineCommandWorkRow) => TimelineCommandWorkRow | null = (
      row,
    ) => row,
  ) => {
    const found = starts.find(jobs, rows, wholeOf);
    return jobs.map(({ id }) => found.get(id)?.outputPath ?? null);
  };

  it("finds the file by the command that ran as the job began", () => {
    const rows = [
      began(1, 4, "/tmp/a.b/a.output"),
      began(6, 9, "/tmp/b.output"),
    ];
    expect(paths([job("b", 7), job("a", 2), job("c", 12)], rows)).toEqual([
      "/tmp/b.output",
      "/tmp/a.b/a.output",
      null,
    ]);
  });

  it("says nothing if two commands could be meant", () => {
    const rows = [began(1, 5, "/tmp/a.output"), began(2, 6, "/tmp/b.output")];
    expect(paths([job("a", 3), job("b", 4)], rows)).toEqual([null, null]);
  });

  it("still knows the file once the command isn't loaded any more", () => {
    const starts = new JobStarts();
    paths([job("a", 2)], [began(1, 4, "/tmp/a.output")], starts);
    expect(paths([job("a", 2)], [], starts)).toEqual(["/tmp/a.output"]);
  });

  it("asks for what was left out of a long command, and only near a job", () => {
    const whole = began(1, 4, "/tmp/a.output");
    const cut = (row: TimelineCommandWorkRow): TimelineCommandWorkRow => ({
      ...row,
      output: "",
      contentDeferred: true,
    });
    const rows = [cut(whole), cut(began(6, 9, "/tmp/b.output"))];
    const starts = new JobStarts();
    const asked: string[] = [];
    let answer: TimelineCommandWorkRow | null = null;
    const wholeOf = ({ id }: TimelineCommandWorkRow) => {
      asked.push(id);
      return answer;
    };
    expect(paths([job("a", 2)], rows, starts, wholeOf)).toEqual([null]);
    answer = whole;
    expect(paths([job("a", 2)], rows, starts, wholeOf)).toEqual([
      "/tmp/a.output",
    ]);
    expect(asked).toEqual([whole.id, whole.id]);
  });

  it("tells a job that is called by its command", () => {
    const jobs = [job("a", 2, "make all"), job("b", 7, "Build it")];
    const rows = [
      began(1, 4, "/tmp/a.output", "make all"),
      began(6, 9, "/tmp/b.output", "make"),
    ];
    const [commands] = describeWork(
      {
        activeWorkflows: [],
        activeBackgroundCommands: jobs,
        pendingTodos: null,
      } as unknown as ThreadTimelineResponse,
      new JobStarts().find(jobs, rows, (row) => row),
    );
    expect(commands?.items).toMatchObject([
      { isCommand: true, outputPath: "/tmp/a.output" },
      { isCommand: false, outputPath: "/tmp/b.output" },
    ]);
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
