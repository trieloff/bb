import type { PendingInteraction, ThreadQueuedMessage } from "@bb/domain";
import { describe, expect, it } from "vitest";
import type { DisplayAsk, DisplayQueued } from "../src/display.js";
import { describeQueue, describeRequests, editQueued } from "../src/index.js";

const NOW = 1_800_000_000_000;

function asked(
  id: string,
  payload: PendingInteraction["payload"],
  rest: { status?: PendingInteraction["status"]; createdAt?: number } = {},
): PendingInteraction {
  return {
    id,
    threadId: "thr_demo",
    turnId: "t1",
    origin: {
      kind: "provider",
      providerId: "demo",
      providerThreadId: "p1",
      providerRequestId: "r1",
    },
    status: "pending",
    statusReason: null,
    createdAt: NOW,
    resolvedAt: null,
    resolution: null,
    payload,
    ...rest,
  } as PendingInteraction;
}

function described(...interactions: PendingInteraction[]): DisplayAsk[] {
  return JSON.parse(describeRequests(JSON.stringify(interactions)));
}

function queued(
  id: string,
  rest: Partial<ThreadQueuedMessage> = {},
): ThreadQueuedMessage {
  return {
    id,
    origin: null,
    originPluginId: null,
    initiator: "user",
    senderThreadId: null,
    threadId: "thr_demo",
    content: [{ type: "text", text: `Message ${id}`, mentions: [] }],
    model: "demo",
    reasoningLevel: "medium",
    permissionMode: "full",
    serviceTier: "default",
    groupWithNext: false,
    sendAt: null,
    state: "queued",
    waitingOn: { kind: "thread-busy" },
    failureReason: null,
    payload: { kind: "inline" },
    systemNotice: null,
    editable: true,
    createdAt: NOW,
    updatedAt: NOW,
    ...rest,
  };
}

function queue(...messages: ThreadQueuedMessage[]): DisplayQueued[] {
  return JSON.parse(describeQueue(JSON.stringify(messages), "active"));
}

describe("requests", () => {
  it("offers a command's decisions with what each grants", () => {
    const sessionGrant = { network: { enabled: true }, fileSystem: null };
    const [ask] = described(
      asked("i1", {
        kind: "approval",
        reason: null,
        availableDecisions: ["deny", "allow_for_session", "allow_once"],
        subject: {
          kind: "command",
          itemId: "c1",
          command: "/bin/zsh -lc 'pnpm test'",
          cwd: "/demo",
          actions: [{ type: "unknown", command: "/bin/zsh -lc 'pnpm test'" }],
          sessionGrant,
        },
      }),
    );
    expect(ask).toMatchObject({
      kind: "approval",
      title: "Run this command?",
      command: "pnpm test",
    });
    if (ask?.kind !== "approval") throw new Error("not an approval");
    expect(ask.details[0]).toBe("/demo");
    expect(ask.details.some((line) => line.includes("pnpm"))).toBe(false);
    expect(ask.choices.map(({ id }) => id)).toEqual([
      "allow_once",
      "allow_for_session",
      "deny",
    ]);
    expect(ask.choices.map(({ resolution }) => JSON.parse(resolution))).toEqual(
      [
        { decision: "allow_once", grantedPermissions: null },
        { decision: "allow_for_session", grantedPermissions: sessionGrant },
        { decision: "deny" },
      ],
    );
  });

  it("leaves only a plugin's form that the app doesn't know to the page", () => {
    const form = { questions: [{ title: "Which?", options: ["One", "Two"] }] };
    const ask = (pluginId: string, rendererId: string) =>
      described({
        ...asked("i1", { kind: "plugin", title: "Which?", data: form }),
        origin: { kind: "plugin", pluginId, rendererId },
      } as PendingInteraction)[0];
    const shown = { id: "i1", isAnswered: false, form };
    expect(ask("provider-codex", "async-question")).toEqual({
      kind: "askedByCodex",
      ...shown,
    });
    expect(ask("ask-user-question", "ask-user-question")).toEqual({
      kind: "asked",
      ...shown,
    });
    expect(ask("provider-codex", "mcp-elicitation")).toEqual({
      kind: "page",
      id: "i1",
    });
  });

  it("puts the oldest first and leaves out what is settled", () => {
    const question = (id: string) => ({
      id,
      prompt: `Which ${id}?`,
      multiSelect: false,
      allowFreeText: true,
      required: true,
    });
    const asks = described(
      asked(
        "late",
        { kind: "user_question", questions: [question("a")] },
        { createdAt: NOW + 5, status: "resolving" },
      ),
      asked(
        "done",
        { kind: "user_question", questions: [question("b")] },
        {
          status: "resolved",
        },
      ),
      asked("early", { kind: "user_question", questions: [question("c")] }),
    );
    expect(asks.map(({ id }) => id)).toEqual(["early", "late"]);
    expect(asks[0]).toMatchObject({
      isAnswered: false,
      questions: [{ prompt: "Which c?", options: [], isRequired: true }],
    });
    expect(asks[1]).toMatchObject({ isAnswered: true });
  });

  it("names a plan's decisions, and leaves a plugin's request to the page", () => {
    const [plan, other] = described(
      asked("p1", {
        kind: "approval",
        reason: null,
        availableDecisions: ["allow_once", "deny"],
        subject: {
          kind: "plan",
          itemId: "p",
          plan: "1. Start",
          planFilePath: null,
        },
      }),
      asked(
        "p2",
        { kind: "demo/form", title: "Pick a seat", data: {} },
        { createdAt: NOW + 1 },
      ),
    );
    expect(plan).toMatchObject({ kind: "plan", plan: "1. Start" });
    if (plan?.kind !== "plan") throw new Error("not a plan");
    expect(plan.choices.map(({ id }) => id)).toEqual(["allow_once", "deny"]);
    expect(other).toEqual({ kind: "page", id: "p2" });
  });
});

describe("a plugin's request", () => {
  const form = { purpose: null, fields: [{ name: "KEY", description: null }] };
  const askedBy = (pluginId: string, rendererId: string) =>
    ({
      ...asked("p1", { kind: "plugin", title: "Add", data: form } as never),
      origin: { kind: "plugin", pluginId, rendererId },
    }) as PendingInteraction;

  it("hands the form for secrets over as it is", () => {
    expect(described(askedBy("secrets", "secret-request"))).toEqual([
      { kind: "secrets", id: "p1", isAnswered: false, form },
    ]);
  });

  it("leaves every other form to the page", () => {
    const page = [{ kind: "page", id: "p1" }];
    expect(described(askedBy("secrets", "other"))).toEqual(page);
    expect(described(askedBy("other", "secret-request"))).toEqual(page);
  });
});

describe("the queue", () => {
  it("says which go one after another, and which go together", () => {
    const messages = queue(
      queued("first", { groupWithNext: true }),
      queued("second"),
      queued("third"),
      queued("timed", { waitingOn: { kind: "time" }, sendAt: NOW }),
      queued("last"),
    );
    expect(messages.map(({ reason, wait }) => [reason, wait])).toEqual([
      ["busy", "Next"],
      ["busy", "With the one above"],
      ["busy", "After the one above"],
      ["time", "{time}"],
      ["busy", "Next"],
    ]);
    expect(messages[0]?.isWithNext).toBe(true);
  });

  it("says what a message waits for, and whether it can go now", () => {
    const messages = queue(
      queued("next"),
      queued("later", { waitingOn: { kind: "time" }, sendAt: NOW + 60_000 }),
      queued("held", {
        waitingOn: {
          kind: "plugin",
          pluginId: "thread-limit",
          reason: "3 of 3 running",
        },
      }),
      queued("reply", { waitingOn: { kind: "interaction" } }),
      queued("broken", { failureReason: "Host is gone" }),
    );
    expect(messages.map(({ wait, canSend }) => [wait, canSend])).toEqual([
      ["Next", true],
      ["{time}", true],
      ["Held by Thread limit · 3 of 3 running", true],
      ["After your answer", false],
      ["Host is gone", true],
    ]);
    expect(messages.at(-1)?.isBad).toBe(true);
    expect(messages.map(({ cause }) => cause)).toEqual([
      null,
      null,
      "3 of 3 running",
      null,
      null,
    ]);
  });

  it("tells the person's messages from bb's and other agents'", () => {
    const [notice, agent, retry] = queue(
      queued("notice", {
        initiator: "system",
        editable: false,
        systemNotice: {
          kind: "child-completed",
          subject: {
            kind: "thread",
            threadId: "thr_child",
            threadName: "Fix the login",
          },
        },
      }),
      queued("agent", { initiator: "agent", senderThreadId: "thr_other" }),
      queued("retry", {
        editable: false,
        payload: {
          kind: "retry",
          retryOfTurnRequestId: "creq_demo",
          attempt: 2,
          reason: "Rate limited",
        } as ThreadQueuedMessage["payload"],
      }),
    );
    expect(notice).toMatchObject({
      title: "Fix the login finished",
      isOwn: false,
      text: null,
    });
    expect(agent).toMatchObject({
      isOwn: false,
      notice: { sort: "letter", from: { threadId: "thr_other" } },
    });
    expect(retry).toMatchObject({
      title: "Retry of the failed turn",
      wait: "Rate limited · attempt 2",
      canReschedule: false,
    });
  });

  it("reads what nobody typed as it will once it's sent", () => {
    const text = (words: string) => ({
      content: [{ type: "text" as const, text: words, mentions: [] }],
    });
    const child = {
      kind: "thread" as const,
      threadId: "thr_child",
      threadName: "Fix the login",
    };
    const messages = queue(
      queued("timer", text("[bb automation due:auto_1]\n\nLook around.")),
      queued("done", {
        initiator: "system",
        systemNotice: { kind: "child-completed", subject: child },
        ...text("[bb system]\n\n@thread:thr_child completed:\n\nAll done"),
      }),
      queued("file", {
        initiator: "agent",
        senderThreadId: "thr_other",
        content: [
          { type: "text", text: "Here it is", mentions: [] },
          { type: "localFile", path: "/demo/a.txt", sizeBytes: 12 },
          { type: "localImage", path: "/demo/a.png" },
          { type: "localFile", path: "/b.txt", visibility: "agent-only" },
        ],
      }),
      queued("mine", text("Look around.")),
    );
    expect(messages.map(({ isOwn }) => isOwn)).toEqual([
      false,
      false,
      false,
      true,
    ]);
    const [timer, done, file, mine] = messages.map(({ notice }) => notice);
    expect(timer).toMatchObject({
      id: "timer",
      sort: "automation",
      automationId: "auto_1",
      text: "Look around.",
      startedAt: NOW,
    });
    expect(done).toMatchObject({
      sort: "letter",
      from: { threadId: "thr_child", name: "Fix the login", did: "finished" },
      text: "All done",
    });
    expect(file).toMatchObject({
      text: "Here it is",
      attachments: {
        images: ["/demo/a.png"],
        files: [{ path: "/demo/a.txt", name: "a.txt", sizeBytes: 12 }],
      },
    });
    expect(mine).toBeNull();
  });

  it("keeps mentions, files and hidden parts when a message is edited", () => {
    const hidden = {
      type: "text" as const,
      text: "for the agent",
      mentions: [],
      visibility: "agent-only" as const,
    };
    const file = { type: "localFile" as const, path: "/demo/a.txt" };
    const resource = {
      kind: "project" as const,
      projectId: "proj_demo",
      label: "demo",
    };
    const message = queued("m", {
      content: [
        hidden,
        {
          type: "text",
          text: "Look at @demo and @demo",
          mentions: [
            { start: 8, end: 13, resource },
            { start: 18, end: 23, resource },
          ],
        },
        file,
      ],
    });
    const edited = editQueued(
      JSON.stringify([message]),
      "m",
      "Please look at @demo soon",
    );
    expect(JSON.parse(edited ?? "null")).toEqual({
      expectedUpdatedAt: NOW,
      input: [
        hidden,
        {
          type: "text",
          text: "Please look at @demo soon",
          mentions: [{ start: 15, end: 20, resource }],
        },
        file,
      ],
    });
    expect(editQueued(JSON.stringify([message]), "gone", "x")).toBeNull();
  });

  it("knows what a plugin sent", () => {
    const event =
      "GitHub check_suite on https://github.com/example/shop/pull/7";
    const say = (text: string) => [
      { type: "text" as const, text, mentions: [] },
    ];
    const [happened, mine] = queue(
      queued("a", { originPluginId: "decisions", content: say(event) }),
      queued("b", { originPluginId: "decisions", content: say("Go ahead") }),
    );
    expect(happened).toMatchObject({
      isOwn: false,
      notice: { sort: "pull", title: { plain: "Checks ran on #7" } },
    });
    expect(mine).toMatchObject({ isOwn: true, notice: null });
  });

  it.each([
    ["[bb automation due:auto_1]\n\n", {}],
    [
      "[bb message from thread:thr_other]\n\n",
      { initiator: "agent", senderThreadId: "thr_other" },
    ],
  ] as const)("keeps %j out of sight while one edits", (lead, from) => {
    const resource = {
      kind: "project" as const,
      projectId: "proj_demo",
      label: "demo",
    };
    const start = lead.length + 5;
    const message = queued("m", {
      ...from,
      content: [
        {
          type: "text",
          text: `${lead}Tidy @demo`,
          mentions: [{ start, end: start + 5, resource }],
        },
      ],
    });
    expect(queue(message)[0]?.text).toBe("Tidy @demo");
    const edit = (text: string) =>
      JSON.parse(editQueued(JSON.stringify([message]), "m", text) ?? "null");
    expect(edit("Please tidy @demo").input).toEqual([
      {
        type: "text",
        text: `${lead}Please tidy @demo`,
        mentions: [{ start: start + 7, end: start + 12, resource }],
      },
    ]);
    expect(edit(" ").input).toEqual([]);
  });
});
