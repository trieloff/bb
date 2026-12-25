import { describe, expect, it } from "vitest";
import type { TimelineRow } from "@bb/server-contract";
import type {
  DisplayActivity,
  DisplayRow,
  DisplayUpdate,
} from "../src/display.js";
import {
  createTimeline,
  pageDocument,
  pageTheme,
  pageTokens,
  type ThreadState,
  type Timeline,
} from "../src/index.js";

const THREAD = "thr_demo";
const START = 1_800_000_000_000;

function base(seq: number, turnId = "t1") {
  return {
    id: `row-${seq}`,
    threadId: THREAD,
    turnId,
    sourceSeqStart: seq,
    sourceSeqEnd: seq,
    startedAt: START + seq * 1000,
    createdAt: START + seq * 1000,
  };
}

function question(seq: number, text: string): TimelineRow {
  return {
    ...base(seq),
    kind: "conversation",
    role: "user",
    messageSeq: seq,
    text,
    mentions: [],
    attachments: null,
    initiator: "user",
    senderThreadId: null,
    systemMessageKind: "unlabeled",
    systemMessageSubject: null,
    turnRequest: { isGrouped: false, kind: "message", status: "accepted" },
  };
}

function answer(seq: number, text: string): TimelineRow {
  return {
    ...base(seq),
    kind: "conversation",
    role: "assistant",
    messageSeq: seq,
    text,
    attachments: null,
    turnRequest: null,
  };
}

function report(
  seq: number,
  text: string,
  rest: Partial<Extract<TimelineRow, { role: "user" }>> = {},
): TimelineRow {
  return {
    ...question(seq, text),
    initiator: "agent",
    senderThreadId: `thr_worker${seq}`,
    ...rest,
  } as TimelineRow;
}

function command(
  seq: number,
  text: string,
  rest: Partial<Extract<TimelineRow, { workKind: "command" }>> = {},
): TimelineRow {
  return {
    ...base(seq),
    kind: "work",
    workKind: "command",
    status: "completed",
    callId: `call-${seq}`,
    command: text,
    description: null,
    cwd: "/demo",
    source: null,
    output: "",
    exitCode: 0,
    completedAt: START + seq * 1000 + 500,
    approvalStatus: null,
    activityIntents: [],
    ...rest,
  };
}

function snapshot(maxSeq: number, rows: TimelineRow[], rest: object = {}) {
  return JSON.stringify({
    maxSeq,
    rows,
    contextBoundarySeq: null,
    completedTurnDisplay: "flat",
    activePromptMode: null,
    activeThinking: null,
    activeWorkflows: [],
    activeBackgroundCommands: [],
    pendingSteers: [],
    pendingTodos: null,
    extensionStates: {},
    providerCommands: [],
    sessionOptions: null,
    modelFallback: null,
    contextWindowUsage: null,
    timelinePage: {
      returnedSegmentCount: 1,
      olderCursor: null,
      historySnapshot: null,
      olderRowsSourceSeqEnd: null,
    },
    tag: `tag-${maxSeq}`,
    ...rest,
  });
}

function thread(rest: Partial<ThreadState> = {}): string {
  return JSON.stringify({
    id: THREAD,
    status: "idle",
    displayStatus: "idle",
    hasPendingInteraction: false,
    updatedAt: START,
    statusChangedAt: START,
    lastReadAt: null,
    latestAttentionAt: START,
    activeTurnDisplay: null,
    ...rest,
  });
}

function render(timeline: Timeline): DisplayUpdate {
  return JSON.parse(timeline.render()) as DisplayUpdate;
}

function started(rows: TimelineRow[], rest: Partial<ThreadState> = {}) {
  const timeline = createTimeline();
  timeline.setThread(thread(rest));
  timeline.receive(snapshot(rows.length, rows));
  return timeline;
}

function activity(row: DisplayRow | undefined): DisplayActivity {
  if (row?.kind !== "activity")
    throw new Error(`Not an activity: ${row?.kind}`);
  return row;
}

describe("what changed", () => {
  it("sends a row once, and again only after it changed", () => {
    const timeline = started([question(1, "Hello"), answer(2, "Hi")]);
    const first = render(timeline);
    expect(first.order).toEqual(["row-1", "row-2"]);
    expect(first.rows.map((row) => row.kind)).toEqual(["user", "answer"]);

    expect(render(timeline)).toMatchObject({ order: null, rows: [] });

    timeline.receive(
      snapshot(3, [question(1, "Hello"), answer(2, "Hi there")]),
    );
    const next = render(timeline);
    expect(next.order).toBeNull();
    expect(next.rows).toMatchObject([{ id: "row-2", text: "Hi there" }]);
  });

  it("applies a delta, and asks for everything when it can't", () => {
    const timeline = createTimeline();
    const nothing = JSON.stringify(null);
    expect(timeline.receive(nothing)).toBe("refetch");
    timeline.receive(snapshot(5, [question(1, "Hello")]));
    expect(timeline.receive(snapshot(4, []))).toBe("ignored");
    expect(timeline.tag()).toBe("tag-5");
  });
});

describe("the live connection", () => {
  const changed = (id: string, ...changes: string[]) =>
    JSON.stringify({ type: "changed", entity: "thread", id, changes });
  const signal = (threadId: string, rows: TimelineRow[]) =>
    JSON.stringify({
      type: "thread-timeline",
      target: { threadId },
      timeline: JSON.parse(snapshot(9, rows)),
    });

  it("takes over what it says of this thread only", () => {
    const timeline = started([question(1, "Hello")]);
    render(timeline);
    const rows = [question(1, "Hello"), answer(2, "Hi")];
    expect(timeline.hear(signal("thr_other", rows))).toBe("ignored");
    expect(timeline.hear(signal(THREAD, rows))).toBe("applied");
    expect(render(timeline).order).toEqual(["row-1", "row-2"]);
  });

  it("knows which changes have something read again", () => {
    const timeline = started([question(1, "Hello")]);
    const outcomes = [
      [THREAD, "status-changed"],
      [THREAD, "title-changed", "history-rewritten"],
      [THREAD, "title-changed"],
      ["thr_other", "status-changed"],
    ].map(([id = "", ...changes]) => timeline.hear(changed(id, ...changes)));
    expect(outcomes).toEqual(["thread", "refetch", "ignored", "ignored"]);
    expect(timeline.hear(JSON.stringify({ type: "pong" }))).toBe("ignored");
  });
});

describe("a running thread", () => {
  it("marks the answer being written and says that it works", () => {
    const running = { status: "active", displayStatus: "active" } as const;
    const timeline = started([question(1, "Hello"), answer(2, "Hi")], running);
    const update = render(timeline);
    expect(update.rows).toMatchObject([{}, { kind: "answer", isLive: true }]);
    expect(update.working).toEqual({
      label: "Working…",
      details: null,
      startedAt: START,
    });

    timeline.setThread(thread());
    const done = render(timeline);
    expect(done.rows).toMatchObject([{ id: "row-2", isLive: false }]);
    expect(done.working).toBeNull();
  });

  it("doesn't say so while it waits for the person", () => {
    const timeline = started([question(1, "Hello")], {
      status: "active",
      displayStatus: "active",
      hasPendingInteraction: true,
    });
    expect(render(timeline).working).toBeNull();
  });
});

describe("a command", () => {
  it("shows what it printed once opened", () => {
    const row = command(2, "ls", { output: "README.md\n" });
    const timeline = started([question(1, "Look"), row, answer(3, "Done")]);
    const closed = activity(render(timeline).rows[1]);
    expect(closed).toMatchObject({
      isExpandable: true,
      isOpen: false,
      bodies: [],
    });

    timeline.setOpen("row-2", true);
    const [open] = render(timeline).rows;
    expect(activity(open).bodies).toMatchObject([
      { kind: "command", command: "ls", output: "README.md\n", exitCode: 0 },
    ]);
  });

  it("fetches output the server left out, and says when that fails", () => {
    const row = command(2, "ls", { contentDeferred: true });
    const timeline = started([question(1, "Look"), row, answer(3, "Done")]);
    expect(render(timeline).requests).toEqual([]);

    timeline.setOpen("row-2", true);
    const asking = render(timeline);
    expect(asking.requests).toMatchObject([
      { rowId: "row-2", query: { turnId: "t1", itemId: "call-2" } },
    ]);
    expect(activity(asking.rows[0]).load).toBe("loading");
    expect(render(timeline).requests).toEqual([]);

    timeline.failDetail("row-2");
    expect(activity(render(timeline).rows[0]).load).toBe("failed");

    timeline.loadDetail("row-2");
    expect(render(timeline).requests).toHaveLength(1);
    const whole = command(2, "ls", { output: "src\n" });
    timeline.addDetail(
      "row-2",
      JSON.stringify({ rows: [whole], olderCursor: null }),
    );
    expect(activity(render(timeline).rows[0])).toMatchObject({
      load: null,
      bodies: [{ kind: "command", output: "src\n" }],
    });
  });
});

describe("older messages", () => {
  const cursor = { anchorSeq: 10, anchorId: "anchor" };
  const page = {
    returnedSegmentCount: 1,
    olderCursor: cursor,
    historySnapshot: null,
    olderRowsSourceSeqEnd: null,
  };

  it("go above the ones there, unless they answer an old question", () => {
    const timeline = createTimeline();
    timeline.setThread(thread());
    timeline.receive(
      snapshot(11, [question(10, "Later"), answer(11, "Yes")], {
        timelinePage: page,
      }),
    );
    expect(render(timeline).hasOlder).toBe(true);
    const query = timeline.olderQuery() ?? "";
    expect(JSON.parse(query)).toMatchObject({ beforeAnchorSeq: "10" });

    const older = snapshot(11, [question(1, "Earlier"), answer(2, "No")]);
    timeline.prepend(
      JSON.stringify({ beforeAnchorSeq: "3", beforeAnchorId: "other" }),
      older,
    );
    expect(render(timeline).order).toBeNull();

    timeline.prepend(query, older);
    const update = render(timeline);
    expect(update.order).toEqual(["row-1", "row-2", "row-10", "row-11"]);
    expect(update.rows).toHaveLength(2);
    expect(update.hasOlder).toBe(false);
  });
});

describe("what's new since the last visit", () => {
  it("is below a line, which stays while the person reads", () => {
    const rows = [question(1, "Hello"), answer(2, "Hi"), answer(3, "Done")];
    const unread = {
      lastReadAt: START + 2500,
      latestAttentionAt: START + 3000,
    };
    const timeline = started(rows, unread);
    expect(render(timeline).order).toEqual([
      "row-1",
      "row-2",
      "unread-divider",
      "row-3",
    ]);
    timeline.setThread(thread({ ...unread, lastReadAt: START + 9000 }));
    expect(render(timeline).order).toBeNull();
  });

  it("may start further up than what's loaded", () => {
    const timeline = createTimeline();
    const unread = {
      lastReadAt: START + 2500,
      latestAttentionAt: START + 11000,
    };
    timeline.setThread(thread(unread));
    timeline.receive(
      snapshot(11, [question(10, "Earlier"), answer(11, "Done")], {
        timelinePage: {
          returnedSegmentCount: 1,
          olderCursor: { anchorSeq: 10, anchorId: "row-10" },
          historySnapshot: null,
          olderRowsSourceSeqEnd: null,
        },
      }),
    );
    expect(render(timeline)).toMatchObject({
      order: ["row-10", "row-11"],
      isNewAbove: true,
    });
  });

  it("tells of what goes on beside the rows only when that changes", () => {
    const rows = [question(1, "Go"), answer(2, "Going")];
    const timeline = started(rows);
    expect(render(timeline).work).toBeNull();
    const todos = (status: string) => ({
      sourceSeq: 2,
      updatedAt: START,
      items: [{ id: "a", text: "Write", status }],
    });
    timeline.receive(snapshot(3, rows, { pendingTodos: todos("pending") }));
    expect(render(timeline).work).toMatchObject([{ label: "0/1 complete" }]);
    expect(render(timeline).work).toBeNull();
    timeline.receive(snapshot(4, rows, { pendingTodos: null }));
    expect(render(timeline).work).toEqual([]);

    const usage = {
      estimated: false,
      modelContextWindow: 1000,
      usedTokens: 420,
    };
    timeline.receive(snapshot(5, rows, { contextWindowUsage: usage }));
    expect(render(timeline).context).toEqual({ usage });
    expect(render(timeline).context).toBeNull();
    timeline.receive(snapshot(6, rows, { contextWindowUsage: null }));
    expect(render(timeline).context).toEqual({ usage: null });
  });
});

describe("messages from other threads", () => {
  const finished = report(4, "All done", {
    initiator: "system",
    senderThreadId: null,
    systemMessageKind: "child-completed",
    systemMessageSubject: {
      kind: "thread",
      threadId: "thr_worker4",
      threadName: "Move the invoices",
    },
  });

  it("fold into one line, which opens", () => {
    const rows = [question(1, "Go"), report(2, "A"), report(3, "B"), finished];
    const timeline = started(rows);
    const [, mail] = render(timeline).rows;
    expect(mail).toMatchObject({
      kind: "mail",
      count: 3,
      senders: ["thr_worker2", "thr_worker3", "thr_worker4"],
      isOpen: false,
      messages: [],
    });
    timeline.setOpen(mail?.id ?? "", true);
    const [opened] = render(timeline).rows;
    if (opened?.kind !== "mail") throw new Error("not open");
    expect(opened.messages.map(({ from }) => from)).toEqual([
      { threadId: "thr_worker2", name: null, did: null },
      { threadId: "thr_worker3", name: null, did: null },
      { threadId: "thr_worker4", name: "Move the invoices", did: "finished" },
    ]);
  });

  it("stay apart where the person left off, and when there is only one", () => {
    const rows = [question(1, "Go"), report(2, "A"), report(3, "B"), finished];
    const timeline = started(rows, {
      lastReadAt: START + 3500,
      latestAttentionAt: START + 4000,
    });
    expect(render(timeline).order).toEqual([
      "row-1",
      "mail:row-2",
      "unread-divider",
      "row-4",
    ]);
    timeline.visit();
    timeline.setThread(thread({ lastReadAt: START + 9000 }));
    expect(render(timeline).order).toEqual(["row-1", "mail:row-2"]);
  });
});

describe("a link to a message", () => {
  const found = (timeline: Timeline, seq: number) =>
    JSON.parse(timeline.reveal(seq));

  it("leads to its row, and opens what it is folded into", () => {
    const rows = [question(1, "Go"), report(2, "A"), report(3, "B")];
    const timeline = started([...rows, answer(4, "Fine")]);
    render(timeline);
    expect(found(timeline, 4)).toEqual({ rowId: "row-4", isOlder: false });
    expect(found(timeline, 3)).toEqual({ rowId: "mail:row-2", isOlder: false });
    expect(render(timeline).rows).toMatchObject([
      { id: "mail:row-2", isOpen: true },
    ]);
    expect(found(timeline, 9)).toEqual({ rowId: null, isOlder: false });
  });

  it("says when older messages have to come first", () => {
    const timeline = createTimeline();
    timeline.setThread(thread());
    timeline.receive(
      snapshot(11, [question(10, "Later")], {
        timelinePage: {
          returnedSegmentCount: 1,
          olderCursor: { anchorSeq: 10, anchorId: "anchor" },
          historySnapshot: null,
          olderRowsSourceSeqEnd: null,
        },
      }),
    );
    expect(found(timeline, 3)).toEqual({ rowId: null, isOlder: true });
  });
});

describe("editing what was sent", () => {
  it("keeps the files and the mentions still in it", () => {
    const mention = (start: number, end: number, label: string) => ({
      start,
      end,
      resource: { kind: "command", label, name: label } as never,
    });
    const row = {
      ...question(1, "Ask @one and @two"),
      mentions: [mention(4, 8, "one"), mention(13, 17, "two")],
      attachments: {
        imageUrls: [],
        localImagePaths: ["/demo/a.png"],
        localFilePaths: ["/demo/b.txt"],
        localFileDetails: [{ path: "/demo/b.txt", name: "b", sizeBytes: 3 }],
        webImages: 0,
        localImages: 1,
        localFiles: 1,
      },
    } as TimelineRow;
    const timeline = started([row, answer(2, "Yes")]);
    const edit = timeline.editSent("row-1", "Please ask @two", "op-1");
    expect(JSON.parse(edit ?? "")).toMatchObject({
      operationId: "op-1",
      expectedRequestSequence: 1,
      input: [
        {
          type: "text",
          text: "Please ask @two",
          mentions: [{ start: 11, end: 15 }],
        },
        { type: "localImage", path: "/demo/a.png" },
        { type: "localFile", path: "/demo/b.txt", name: "b", sizeBytes: 3 },
      ],
    });
    expect(timeline.editSent("row-2", "No", "op-2")).toBeNull();
  });
});

describe("pages", () => {
  it("get the thread's colours and a way to tell how high they are", () => {
    expect(JSON.parse(pageTokens())).toContain("--timeline-accent");
    const look = JSON.stringify({
      isDark: true,
      tokens: { "--timeline-accent": "#5e61f2" },
      isClear: true,
    });
    const page = pageDocument("<p>Hi</p>", "https://demo.example/", look);
    expect(page).toContain("--brand:#5e61f2;");
    expect(page).toContain("background:transparent!important");
    expect(page).toContain("ui/notifications/size-changed");
    expect(JSON.parse(pageTheme(look)).params).toMatchObject({
      theme: "dark",
      styles: { variables: { "--brand": "#5e61f2" } },
    });
  });
});
