import { describe, expect, it } from "vitest";
import type {
  ThreadTimelineResponse,
  TimelineCommandWorkRow,
} from "@bb/server-contract";
import { describeStep } from "../src/step.js";

function command(
  id: string,
  rest: Partial<TimelineCommandWorkRow> = {},
): TimelineCommandWorkRow {
  return {
    id,
    threadId: "thr_demo",
    turnId: null,
    sourceSeqStart: 1,
    sourceSeqEnd: 1,
    startedAt: 1000,
    createdAt: 1000,
    kind: "work",
    workKind: "command",
    status: "completed",
    callId: `call-${id}`,
    command: "make lamps",
    description: null,
    cwd: null,
    source: null,
    output: "",
    exitCode: 0,
    completedAt: 1000,
    approvalStatus: null,
    activityIntents: [],
    ...rest,
  } as TimelineCommandWorkRow;
}

function step(rest: Partial<ThreadTimelineResponse>) {
  return describeStep(
    JSON.stringify({
      rows: [],
      activeThinking: null,
      pendingTodos: null,
      ...rest,
    }),
  );
}

describe("describeStep", () => {
  it("has nothing to say about a turn that has only just begun", () => {
    expect(step({})).toBeNull();
  });

  it("names the step of the list being worked on before anything else", () => {
    expect(
      step({
        rows: [command("a")],
        pendingTodos: {
          sourceSeq: 1,
          updatedAt: 1,
          items: [
            { id: "1", text: "Buy the bulbs", status: "completed" },
            { id: "2", text: "Hang  the\nlamps", status: "in_progress" },
            { id: "3", text: "Switch them on", status: "pending" },
          ],
        },
      }),
    ).toBe("Hang the lamps");
  });

  it("names the latest command, and one that is running by what it is for", () => {
    expect(step({ rows: [command("a")] })).toMatch(/^Ran make lamps/u);
    expect(
      step({
        rows: [
          command("a"),
          command("b", {
            status: "pending",
            description: "Count the lamps",
            completedAt: null,
          }),
        ],
      }),
    ).toMatch(/Count the lamps|Running 2 commands/u);
  });

  it("keeps a command as long as a page to what a row can show", () => {
    const long = step({ rows: [command("a", { command: "x ".repeat(4000) })] });
    expect(long?.length).toBeLessThanOrEqual(240);
  });

  it("leaves out what only sets variables", () => {
    const title = (text: string) =>
      step({ rows: [command("a", { command: text, status: "pending" })] });
    expect(title("export HOME=/tmp/a; make lamps")).toBe(title("make lamps"));
    expect(title("make lamps")).toContain("make lamps");
  });
});
