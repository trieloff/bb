import { describe, expect, it } from "vitest";
import type { TimelineRow } from "@bb/server-contract";
import type {
  DisplayCallContent,
  DisplayRow,
  DisplayRun,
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

function run(row: DisplayRow | undefined): DisplayRun {
  if (row?.kind !== "run") throw new Error(`Not a run: ${row?.kind}`);
  return row;
}

function call(timeline: Timeline, id: string, isWhole = false) {
  return JSON.parse(timeline.call(id, isWhole)) as DisplayCallContent;
}

function thought(seq: number, detail: string, rest: object = {}): TimelineRow {
  return {
    ...base(seq),
    kind: "system",
    systemKind: "operation",
    operationKind: "reasoning",
    reasoningId: `thought-${seq}`,
    title: "Thought",
    detail,
    status: "completed",
    completedAt: START + seq * 1000,
    ...rest,
  } as TimelineRow;
}

function picture(seq: number, path: string): TimelineRow {
  return {
    ...base(seq),
    kind: "work",
    workKind: "image-view",
    status: "completed",
    callId: `call-${seq}`,
    path,
    completedAt: START + seq * 1000,
  };
}

describe("what changed", () => {
  it("leads to the threads an answer names, but not to those right above it", () => {
    const timeline = createTimeline();
    const [one, two] = ["thr_aaaaaaaaaa", "thr_bbbbbbbbbb"];
    timeline.setThread(thread({ id: "thr_cccccccccc" }));
    timeline.receive(
      snapshot(4, [
        question(1, "How is it going?"),
        answer(
          2,
          `Ask @thread:${one} and @thread:${two}#msg=4, not @thread:thr_cccccccccc.\n\n\`\`\`\n@thread:thr_dddddddddd\n\`\`\``,
        ),
        report(3, "Done.", { senderThreadId: one }),
        answer(4, `@thread:${one} is done, @thread:${two} isn't.`),
      ]),
    );
    const { rows } = JSON.parse(timeline.render()) as DisplayUpdate;
    expect(
      rows.flatMap((row) => (row.kind === "answer" ? [row.threads] : [])),
    ).toEqual([[one, two], [two]]);
  });

  it("doesn't lead to a thread the call right above started", () => {
    const [started, named] = ["thr_aaaaaaaaaa", "thr_bbbbbbbbbb"];
    const timeline = createTimeline();
    timeline.receive(
      snapshot(2, [
        command(1, `bb thread spawn --prompt "As ${named} did"`, {
          output: `Thread spawned: ${started}`,
        }),
        answer(2, `@thread:${started} goes on like @thread:${named}.`),
      ]),
    );
    const { rows } = JSON.parse(timeline.render()) as DisplayUpdate;
    expect(rows.at(-1)).toMatchObject({ threads: [named] });
  });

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
      [THREAD, "archived-changed"],
      [THREAD, "title-changed", "history-rewritten"],
      [THREAD, "title-changed"],
      ["thr_other", "status-changed"],
    ].map(([id = "", ...changes]) => timeline.hear(changed(id, ...changes)));
    expect(outcomes).toEqual([
      "thread",
      "thread",
      "refetch",
      "ignored",
      "ignored",
    ]);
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

describe("what the agent did between two texts", () => {
  it("goes on in a run of its own after a picture", () => {
    const rows = [
      question(1, "Go"),
      command(2, "one"),
      picture(3, "/demo/a.png"),
      picture(4, "/demo/b.png"),
      command(5, "two"),
      command(6, "three"),
      picture(7, "/demo/c.png"),
    ];
    const runs = render(started(rows)).rows.flatMap((row) =>
      row.kind === "run" ? [row] : [],
    );
    expect(
      runs.map(({ calls, pictures }) => [
        ...calls.map(({ title }) => title),
        ...pictures.map(({ path }) => path),
      ]),
    ).toEqual([
      ["one", "/demo/a.png", "/demo/b.png"],
      ["two", "three", "/demo/c.png"],
    ]);
  });

  it("doesn't show again what the person sent once the agent reads it", () => {
    const sent = {
      ...question(1, "Look"),
      attachments: {
        imageUrls: [],
        localImagePaths: ["garden-17-ab.png"],
        localFilePaths: [],
        localFileDetails: [],
        webImages: 0,
        localImages: 1,
        localFiles: 0,
      },
    } as TimelineRow;
    const timeline = started([
      sent,
      picture(2, "/store/files/garden-17-ab.png"),
      answer(3, "A garden."),
      command(4, "one"),
      picture(5, "/store/files/garden-17-ab.png"),
      command(6, "two"),
      picture(7, "/store/files/shed.png"),
    ]);
    const { order, rows } = render(timeline);
    expect(order).toEqual(["row-1", "row-3", "run:row-4"]);
    const { calls, pictures } = run(rows[2]);
    expect(calls.map(({ title }) => title)).toEqual(["one", "two"]);
    expect(pictures.map(({ path }) => path)).toEqual(["/store/files/shed.png"]);
  });

  it("has the ports a command shares, wherever in it", () => {
    const script = `${"echo waters the garden\n".repeat(400)}bb connect expose 8000`;
    const timeline = started([
      question(1, "Share it"),
      command(2, script),
      command(3, "cd a; bb connect expose 3000 --json; bb connect  expose 80"),
      command(4, "bb connect unexpose 81; bb connect shares"),
    ]);
    const { calls } = run(render(timeline).rows[1]);
    expect(calls.map(({ ports }) => ports)).toEqual([[8000], [3000, 80], []]);
  });

  it("has a film or a model the agent read among its pictures", () => {
    const read = (seq: number, path: string, status = "completed") =>
      ({
        ...picture(seq, path),
        workKind: "file-read",
        cmd: null,
        status,
      }) as TimelineRow;
    const { rows } = render(
      started([
        question(1, "How does it look?"),
        read(2, "/demo/lamp.stl"),
        read(3, "/demo/tour.mp4", "error"),
        read(4, "/demo/lamp.ts"),
        answer(5, "Fine."),
      ]),
    );
    const runs = Object.values(rows).flatMap((row) =>
      row.kind === "run" ? [row] : [],
    );
    expect(runs.flatMap((row) => row.pictures.map(({ path }) => path))).toEqual(
      ["/demo/lamp.stl"],
    );
    expect(runs.flatMap((row) => row.calls)).toHaveLength(2);
  });

  it("is one run, with its calls in their order and its pictures", () => {
    const timeline = started([
      question(1, "Look"),
      thought(2, "**First** the folder, then **/*.ts"),
      command(3, "cd /demo && ls -la\n"),
      command(4, "make", { status: "error", exitCode: 2 }),
      picture(5, "/demo/a.png"),
      answer(6, "Then the rest"),
      command(7, "ls"),
      answer(8, "Done"),
    ]);
    const { order, rows } = render(timeline);
    expect(order).toEqual([
      "row-1",
      "run:row-3",
      "row-6",
      "run:row-7",
      "row-8",
    ]);
    const { calls, pictures, isLive } = run(rows[1]);
    expect(calls).toMatchObject([
      { id: "row-3", title: "ls -la", state: "done", note: null },
      { id: "row-4", title: "make", state: "failed", note: "Exit 2" },
    ]);
    expect(pictures).toEqual([{ id: "row-5", path: "/demo/a.png" }]);
    expect(isLive).toBe(false);
    expect(call(timeline, "row-3", true)).toEqual({
      look: null,
      body: {
        kind: "command",
        command: "cd /demo && ls -la",
        output: "",
        note: null,
      },
      thoughts: ["First the folder, then **/*.ts"],
      requests: [],
    });
  });

  it("grows while the agent works, and leaves a last thought to the end", () => {
    const running = { status: "active", displayStatus: "active" } as const;
    const rows = [question(1, "Look"), thought(2, "**Reading the folder**")];
    const timeline = started(rows, running);
    const first = render(timeline);
    expect(first.order).toEqual(["row-1"]);
    expect(first.working).toMatchObject({
      label: "Reading the folder",
      details: null,
    });
    const longer = thought(2, "**Reading the folder**\n\nIt has two files.");
    timeline.receive(snapshot(2, [question(1, "Look"), longer]));
    expect(render(timeline).working).toMatchObject({
      label: "Reading the folder",
      details: "It has two files.",
    });

    const pending = { status: "pending", completedAt: null } as const;
    timeline.receive(snapshot(3, [...rows, command(3, "ls", pending)]));
    const begun = run(render(timeline).rows[0]);
    expect(begun).toMatchObject({
      isLive: true,
      calls: [{ state: "running" }],
    });

    const output = { ...pending, output: "a.ts\n" };
    timeline.receive(snapshot(4, [...rows, command(3, "ls", output)]));
    const more = run(render(timeline).rows[0]);
    expect(more.calls[0]?.version).not.toBe(begun.calls[0]?.version);
    expect(call(timeline, "row-3").body).toMatchObject({ output: "a.ts\n" });
  });

  it("fetches output the server left out, once, and again after it failed", () => {
    const row = command(2, "ls", { contentDeferred: true });
    const timeline = started([question(1, "Look"), row, answer(3, "Done")]);
    expect(render(timeline).requests).toEqual([]);
    const asking = call(timeline, "row-2");
    expect(asking.body).toBeNull();
    expect(asking.requests).toMatchObject([
      { rowId: "row-2", query: { turnId: "t1", itemId: "call-2" } },
    ]);
    expect(call(timeline, "row-2").requests).toEqual([]);
    expect(render(timeline).requests).toEqual([]);

    timeline.failDetail("row-2");
    expect(call(timeline, "row-2").requests).toHaveLength(1);
    const whole = command(2, "ls", { output: "src\n" });
    timeline.addDetail(
      "row-2",
      JSON.stringify({ rows: [whole], olderCursor: null }),
    );
    expect(call(timeline, "row-2")).toMatchObject({
      body: { kind: "command", output: "src\n" },
      requests: [],
    });
  });

  it("fetches what tells where a job's output goes", () => {
    const job = {
      ...base(3),
      kind: "work",
      workKind: "workflow",
      status: "pending",
      itemId: "job",
      taskType: "local_bash",
      description: "Build",
      taskStatus: "running",
      stoppable: true,
      script: null,
    };
    const timeline = started([question(1, "Build")]);
    const jobs = { activeBackgroundCommands: [job] };
    timeline.receive(snapshot(5, [question(1, "Build")], jobs));
    const { requests, work } = render(timeline);
    expect(work?.[0]?.items).toMatchObject([{ outputPath: null }]);
    expect(requests).toHaveLength(1);
    const output = "Output is being written to: /tmp/a.output. More";
    const range = { sourceSeqStart: 2, sourceSeqEnd: 4 };
    const rows = [command(2, "make", { ...range, output })];
    timeline.addDetail(
      requests[0]?.rowId ?? "",
      JSON.stringify({ rows, olderCursor: null }),
    );
    expect(render(timeline).work?.[0]?.items).toMatchObject([
      { outputPath: "/tmp/a.output" },
    ]);
  });

  it("gets by with a part of long output until all of it is wanted", () => {
    const outputPreview = {
      experimental_fullOutputAvailability: "available" as const,
      totalChars: 9000,
    };
    const row = command(2, "ls", { output: "a…z", outputPreview });
    const timeline = started([question(1, "Look"), row, answer(3, "Done")]);
    render(timeline);
    expect(call(timeline, "row-2")).toMatchObject({
      body: { output: "a…z" },
      requests: [],
    });
    expect(call(timeline, "row-2", true).requests).toHaveLength(1);
  });

  it("names a server's tool without what only programs read", () => {
    const row = {
      ...base(2),
      kind: "work",
      workKind: "tool",
      status: "completed",
      callId: "call-2",
      toolName: "mcp__browser__open",
      toolArgs: { url: "http://localhost:4000" },
      output: "",
      completedAt: START + 2000,
      approvalStatus: null,
    } as TimelineRow;
    const timeline = started([question(1, "Look"), row, answer(3, "Done")]);
    expect(run(render(timeline).rows[1]).calls[0]?.title).toMatch(
      /^browser: open/u,
    );
  });

  it("is sent again only when something in it changed", () => {
    const rows = [question(1, "Look"), command(2, "ls"), answer(3, "Done")];
    const timeline = started(rows);
    render(timeline);
    timeline.receive(snapshot(4, [...rows, answer(4, "Really")]));
    expect(render(timeline).rows.map(({ id }) => id)).toEqual(["row-4"]);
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
  const finished = report(
    4,
    "[bb system]\n\n@thread:thr_worker4 completed:\n\nAll done",
    {
      initiator: "system",
      senderThreadId: null,
      systemMessageKind: "child-completed",
      systemMessageSubject: {
        kind: "thread",
        threadId: "thr_worker4",
        threadName: "Move the invoices",
      },
    },
  );

  it("come together", () => {
    const rows = [question(1, "Go"), report(2, "A"), report(3, "B"), finished];
    const [, mail] = render(started(rows)).rows;
    if (mail?.kind !== "mail") throw new Error("not together");
    expect(mail.messages.map(({ from, text }) => ({ from, text }))).toEqual([
      { from: { threadId: "thr_worker2", name: null, did: null }, text: "A" },
      { from: { threadId: "thr_worker3", name: null, did: null }, text: "B" },
      {
        from: {
          threadId: "thr_worker4",
          name: "Move the invoices",
          did: "finished",
        },
        text: "All done",
      },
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

describe("a lost connection to the provider", () => {
  const lost = (seq: number): TimelineRow => ({
    ...base(seq),
    kind: "system",
    systemKind: "reconnect",
    title: "Reconnecting... 2/5",
    detail: "The stream ended",
    status: null,
  });

  it("is said by the running step, and leaves nothing behind", () => {
    const running = { status: "active", displayStatus: "active" } as const;
    const rows = [question(1, "Go"), command(2, "make lamps"), lost(3)];
    const timeline = started(rows, running);
    const first = render(timeline);
    expect(first.order).toEqual(["row-1", "run:row-2"]);
    expect(first.working).toMatchObject({
      label: "Reconnecting…",
      details: "Reconnecting... 2/5\n\nThe stream ended",
    });
    timeline.receive(snapshot(11, [...rows, command(4, "make chairs")]));
    const next = render(timeline);
    expect(next.working?.label).toBe("Working…");
    expect(next.rows).toHaveLength(1);
    expect((next.rows[0] as DisplayRun).calls).toHaveLength(2);
  });

  it("isn't said again once the agent thinks", () => {
    const timeline = started([question(1, "Go"), lost(3)], {
      status: "active",
      displayStatus: "active",
    });
    timeline.receive(
      snapshot(11, [question(1, "Go"), lost(3)], {
        activeThinking: {
          id: "thought",
          text: "",
          startedAt: START,
          updatedAt: START + 9000,
        },
      }),
    );
    expect(render(timeline).working?.label).toBe("Thinking…");
  });

  it("leaves nothing in a thread that ended with it", () => {
    const update = render(started([question(1, "Go"), lost(3)]));
    expect(update.order).toEqual(["row-1"]);
    expect(update.working).toBeNull();
  });
});

describe("a terminal's title", () => {
  const title = (text: string) => {
    const { rows } = render(started([question(1, "Go"), command(2, text)]));
    return rows.flatMap((row) => (row.kind === "run" ? row.calls : []))[0]
      ?.title;
  };

  it.each([
    ["export HOME=/tmp/a; make lamps", "make lamps"],
    ["export A=1 B='x; y' && make lamps", "make lamps"],
    ['S=$(mktemp -d); T="$S/a b"\nmake lamps', "make lamps"],
    ["cd /demo && S=a; cd lamps; make", "make"],
    ["unset A B; make lamps", "make lamps"],
    ["S=1 make lamps; ls", "S=1 make lamps; ls"],
    ["S=$(wc -l < $(ls)); ls", "ls"],
    ["export HOME=/tmp/a", "export HOME=/tmp/a"],
    ["export HOME=/tmp/a;", "export HOME=/tmp/a;"],
    ["exports=1 make; ls", "exports=1 make; ls"],
  ])("leaves out what only sets variables: %s", (text, shown) => {
    expect(title(text)).toBe(shown);
  });

  it("is found at once in a long command that never ends its quotes", () => {
    const start = performance.now();
    title(`A=${"a".repeat(3000)} B="${"b ".repeat(20000)}`);
    expect(performance.now() - start).toBeLessThan(500);
  });
});

describe("messages nobody typed", () => {
  const read = (text: string) => {
    const [row] = render(started([question(1, text)])).rows;
    return row?.kind === "notice"
      ? { sort: row.sort, title: row.title.plain, text: row.text }
      : (row?.kind ?? null);
  };

  it.each([
    ["Callback: #12 is green.", "Callback", "#12 is green."],
    ["Callback (one time): look again.", "Callback", "Look again."],
    ["[watch] The review has ended.", "Watch", "The review has ended."],
    [
      "Shop janitor: your scratch folder is 2 GB. Clean up: now.",
      "Shop janitor",
      "Your scratch folder is 2 GB. Clean up: now.",
    ],
    [
      "Daily check (automated reminder from the lead, thr_lead). Look around.",
      "Daily check",
      "Look around.",
    ],
    [
      "[bb automation due:auto_1]\n\nLook around.",
      "Automation",
      "Look around.",
    ],
  ])("say what sent them: %s", (message, title, text) => {
    expect(read(message)).toEqual({ sort: "automation", title, text });
  });

  it("say what changed in a pull request", () => {
    const message = (title: string) =>
      `GitHub pull request #214 changed while this thread was snoozed.\n${title}https://example.com/pull/214\n\nWhat changed:\n- checks FAILURE → SUCCESS\n- new review\n\nPlease inspect the pull request and continue any work this update unblocks.`;
    expect(read(message("fix(*): Add [dark] theme\n"))).toEqual({
      sort: "pull",
      title: "#214 changed",
      text: "[fix(\\*): Add \\[dark\\] theme](https://example.com/pull/214)\n\n- checks FAILURE → SUCCESS\n- new review",
    });
    const [row] = render(started([question(1, message("Lamps\n"))])).rows;
    expect(row).toMatchObject({
      beside: "- checks FAILURE → SUCCESS\n- new review",
    });
    expect(read(message(""))).toMatchObject({
      text: expect.stringMatching(
        /^\[https:\/\/example\.com\/pull\/214\]\(https/u,
      ),
    });
  });

  it("are quiet about a snooze that ended", () => {
    expect(read("Your snooze has ended. At 20:00 check CI.")).toMatchObject({
      sort: "snooze",
      title: "Snooze ended",
    });
  });

  it.each([
    "Question: does it work?",
    "Callback functions are missing",
    "Task: fix the login",
    "Look at the watcher: it hangs",
    "Watcher: it hangs",
    "[x] done",
    "[see here](https://example.com)",
    "[Dark theme] looks good",
    "Check the page (automated tests are fine)",
  ])("aren't these: %s", (message) => expect(read(message)).toBe("user"));
});

describe("a message a plugin sent", () => {
  const asked = (seq: number, plugin?: string) => ({
    seq,
    data: plugin === undefined ? {} : { originPluginId: plugin },
  });
  const event =
    "GitHub issue_comment on https://github.com/example/shop/pull/7";
  const rows = [
    question(3, "Go"),
    question(5, event),
    question(7, "The nightly report is ready."),
    question(9, "Say it aloud"),
  ];

  it("is told by who sent it, and not by its words", () => {
    const timeline = started(rows);
    expect(render(timeline).rows.map(({ kind }) => kind)).toEqual(
      rows.map(() => "user"),
    );
    expect(JSON.parse(timeline.originsQuery() ?? "null")).toMatchObject({
      afterSeq: "2",
      beforeSeq: "10",
      types: "client/turn/requested",
    });
    timeline.addOrigins(
      JSON.stringify([
        asked(3),
        asked(5, "decisions"),
        asked(7, "night-report"),
        asked(9, "audio"),
      ]),
    );
    expect(timeline.originsQuery()).toBeNull();
    const update = render(timeline);
    const [mail] = update.rows;
    expect(update.order).toEqual(["row-3", "mail:row-5", "row-9"]);
    expect(mail).toMatchObject({
      messages: [
        {
          sort: "pull",
          title: { plain: "Comment on #7" },
          text: "[example/shop#7](https://github.com/example/shop/pull/7)",
          beside: "",
        },
        {
          sort: "automation",
          title: { plain: "Night report" },
          text: "The nightly report is ready.",
        },
      ],
    });
  });

  it("is only asked for once, and page by page", () => {
    const timeline = started(rows);
    timeline.addOrigins(
      JSON.stringify(Array.from({ length: 100 }, () => asked(5))),
    );
    expect(JSON.parse(timeline.originsQuery() ?? "null")).toMatchObject({
      afterSeq: "6",
    });
    timeline.addOrigins("[]");
    expect(timeline.originsQuery()).toBeNull();
    timeline.receive(snapshot(11, [...rows, question(11, "More")]));
    expect(JSON.parse(timeline.originsQuery() ?? "null")).toMatchObject({
      afterSeq: "10",
      beforeSeq: "12",
    });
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
