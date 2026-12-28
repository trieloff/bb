import { describe, expect, it } from "vitest";
import type { TimelineRow } from "@bb/server-contract";
import type { DisplayFault, DisplayRow } from "../src/display.js";
import { faultOf, gatherFaults } from "../src/faults.js";

const START = 1_800_000_000_000;

const base = (seq: number) => ({
  id: `row-${seq}`,
  threadId: "thr_demo",
  turnId: "t1",
  sourceSeqStart: seq,
  sourceSeqEnd: seq,
  startedAt: START + seq * 1000,
  createdAt: START + seq * 1000,
});

const said = (text: string, seq = 1): TimelineRow => ({
  ...base(seq),
  kind: "conversation",
  role: "assistant",
  messageSeq: seq,
  text,
  attachments: null,
  turnRequest: null,
});

const failed = (
  title: string,
  detail: string | null,
  seq = 1,
  rest: object = {},
) =>
  ({
    ...base(seq),
    kind: "system",
    systemKind: "error",
    title,
    detail,
    status: "error",
    ...rest,
  }) as TimelineRow;

const read = (row: TimelineRow) => {
  const fault = faultOf(row);
  if (fault === null) return null;
  return [fault.sort, fault.title, fault.note, fault.command];
};

const gathered = (...rows: TimelineRow[]) =>
  gatherFaults(
    rows.map((row) => faultOf(row) ?? ({ kind: "answer" } as DisplayRow)),
  ) as DisplayFault[];

describe("an error the agent hands on as its answer", () => {
  it.each([
    [
      "Error: You have exceeded your monthly quota (Request ID: A1B2:3C4D5E:6F7A8B:9C0D1E:2F3A4B5C)",
      ["limit", "Monthly quota used up", null, null],
    ],
    [
      "You've hit your weekly limit · resets Nov 9 at 12am (Europe/Berlin) · out of usage credits",
      ["limit", "Weekly limit reached", "Resets Nov 9 at 12am", null],
    ],
    [
      "You've hit your session limit · resets 3pm (Europe/Berlin)",
      ["limit", "Usage limit reached", "Resets 3pm", null],
    ],
    [
      "Failed to authenticate: this login reached its time limit and cannot be renewed. Run `claude auth login` to sign in again, or use `claude setup-token`",
      ["access", "Signed out", null, "claude auth login"],
    ],
    [
      "Not logged in · Please run /login",
      ["access", "Signed out", null, "/login"],
    ],
    [
      "API Error: Can't reach the API server — check your internet or DNS (ENOTFOUND)",
      ["network", "No connection", null, null],
    ],
    [
      "API Error: The response stopped arriving. The response above may be incomplete.",
      ["network", "Connection lost", null, null],
    ],
    ["Prompt is too long", ["length", "Thread is too long", null, null]],
    ["Error: the disk is full.", ["other", "The disk is full", null, null]],
  ])("%s", (text, expected) => {
    expect(read(said(text))).toEqual(expected);
  });

  it("isn't what an agent says about one", () => {
    for (const text of [
      "The build stopped with an error: the disk is full.",
      "Error handling is in place now.",
      "You've hit your stride.",
      "Not logged into the test server yet, so I skipped it.",
      `Error: ${"what I tried, step by step. ".repeat(30)}`,
    ]) {
      expect(faultOf(said(text)), text).toBeNull();
    }
  });
});

describe("an error the server tells of", () => {
  it.each([
    [
      failed("Provider rate limit reached", "Too many requests"),
      ["limit", "Usage limit reached", null, null],
    ],
    [
      failed("Provider internal error", "Service unavailable: try later."),
      ["provider", "Provider overloaded", null, null],
    ],
    [
      failed("Provider stopped with: content_filtered", null),
      ["refused", "Request refused", null, null],
    ],
    [
      failed(
        "Thread interrupted because the host daemon disconnected",
        "Please retry the thread to continue.",
      ),
      ["network", "Computer disconnected", null, null],
    ],
    [
      failed("Provisioning thread failed", "git worktree add: exit 128"),
      [
        "other",
        "Provisioning thread failed",
        "Git worktree add: exit 128",
        null,
      ],
    ],
    [
      failed(
        "Provider error",
        "Validation error: The model returned the following errors: The picture is larger than this model takes, which is 5 MB for each one of them.",
      ),
      [
        "other",
        "Error",
        "The picture is larger than this model takes, which is 5 MB for each one of them.",
        null,
      ],
    ],
  ])("is read as well", (row, expected) => {
    expect(read(row)).toEqual(expected);
  });

  it("isn't one while it still tries", () => {
    const rest = { systemKind: "reconnect", status: null };
    expect(faultOf(failed("Reconnecting... 2/5", null, 1, rest))).toBeNull();
  });
});

describe("several in a row", () => {
  const limit = "You've hit your weekly limit · resets 12am (Europe/Berlin)";
  const told = "Provider rate limit reached";

  it("are one if the server only repeats the answer", () => {
    const rows = gathered(said(limit, 1), failed(told, limit, 2));
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ id: "row-1", count: 1 });
  });

  it("are counted if they're of the same kind", () => {
    const rows = gathered(
      said(limit, 1),
      failed(told, limit, 2),
      said(limit, 3),
      failed(told, limit, 4),
    );
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ count: 2, note: "Resets 12am" });
  });

  it("stay apart if they aren't, or something is between them", () => {
    expect(
      gathered(said(limit, 1), said("Prompt is too long", 2)),
    ).toHaveLength(2);
    expect(
      gathered(said(limit, 1), said("Done.", 2), said(limit, 3)),
    ).toHaveLength(3);
  });
});
