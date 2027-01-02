import { rowsNamed } from "./stand-in-rows.mjs";

const MINUTE = 60_000;

const question = (id, prompt, options, rest = {}) => ({
  id,
  prompt,
  multiSelect: false,
  allowFreeText: true,
  required: true,
  options: options.map((label) => ({ label, value: label })),
  ...rest,
});

const approval = (subject, availableDecisions, reason = null) => ({
  kind: "approval",
  reason,
  availableDecisions,
  subject,
});

const plan = `1. Read the tokens from \`theme.css\` instead of the four places that repeat them.
2. Add a **dark** set, and follow the system until someone chooses.
3. Keep the choice in local storage, and apply it before the first paint.

| Step | Files | Risk |
| --- | --- | --- |
| Tokens | 6 | Low |
| Toggle | 2 | Low |
| First paint | 1 | Needs a check in Safari |

Then I run the visual tests, and compare both themes page by page.`;

const payloads = {
  question: {
    kind: "user_question",
    questions: [
      question("where", "Where should the toggle go?", [
        "In the header (Recommended)",
        "In the settings",
        "Both",
      ]),
    ],
  },
  questions: {
    kind: "user_question",
    questions: [
      question("where", "Where should the toggle go?", [
        "In the header (Recommended)",
        "In the settings",
      ]),
      question("pages", "Which pages get it first?", ["Home", "Cart", "Help"], {
        multiSelect: true,
      }),
      question("notes", "Anything else I should know?", [], {
        required: false,
      }),
    ],
  },
  codex: {
    kind: "plugin",
    title:
      "The preview has no second display yet. Can you connect one, and say what…",
    data: {
      questions: [
        {
          title:
            "The preview has no second display yet. Can you connect one, and say what it shows? Any size will do.",
          options: ["It shows the shop", "It stays dark", "There is no other"],
        },
      ],
    },
  },
  approval: approval(
    {
      kind: "command",
      itemId: "c1",
      command: "/bin/zsh -lc 'pnpm test --filter theme'",
      cwd: "/demo-app",
      actions: [
        {
          type: "unknown",
          command: "/bin/zsh -lc 'pnpm test --filter theme'",
        },
      ],
      sessionGrant: { network: { enabled: true }, fileSystem: null },
    },
    ["deny", "allow_for_session", "allow_once"],
  ),
  plan: approval({ kind: "plan", itemId: "p1", plan, planFilePath: null }, [
    "deny",
    "allow_once",
  ]),
  secrets: {
    kind: "plugin",
    title: "Add secrets",
    data: {
      purpose: "Lets the shop send receipts and take test payments.",
      destination: {
        kind: "dotenv",
        path: "/Users/demo/Developer/demo-app/apps/shop/.env.local",
      },
      fields: [
        {
          name: "MAIL_API_KEY",
          description: "API key of the mail service, for receipts",
        },
        { name: "PAYMENTS_TOKEN", description: null },
      ],
    },
  },
  secret: {
    kind: "plugin",
    title: "Add a secret",
    data: {
      purpose: "Lets the shop take test payments.",
      destination: { kind: "dotenv", path: "/demo-app/apps/shop/.env.local" },
      fields: [
        {
          name: "PAYMENTS_TOKEN",
          description: "Test key of the payment service",
        },
      ],
    },
  },
  form: {
    kind: "plugin",
    title: "Pick a palette",
    data: { colors: ["#224488", "#cc6633"] },
  },
};

const plugins = {
  codex: { pluginId: "provider-codex", rendererId: "async-question" },
  secret: { pluginId: "secrets", rendererId: "secret-request" },
  secrets: { pluginId: "secrets", rendererId: "secret-request" },
  form: { pluginId: "palettes", rendererId: "palette" },
};

const overload = {
  kind: "plugin",
  pluginId: "thread-limit",
  reason: "Demo Mac is busy (CPU 96% busy)",
};

const queued = {
  next: { text: "Then check the contrast of the links" },
  later: {
    text: "Post the result in the release thread",
    waitingOn: { kind: "time" },
    sendAt: () => Date.now() + 90 * MINUTE,
  },
  failed: { text: "Deploy a preview", failureReason: "The host is offline" },
  held: {
    text: "Then check the contrast of the links",
    waitingOn: overload,
  },
  timer: {
    text: "[bb automation due:auto_demo1]\n\nRead the newest notes, then see whether the nightly run is **green**.",
    waitingOn: overload,
  },
  report: {
    text: "The new index is in place. It takes a third of the time.",
    initiator: "agent",
    senderThreadId: "thr_demo00000003",
    waitingOn: overload,
  },
};

const task = (id, rest) => ({
  id: `work_${id}`,
  turnId: null,
  sourceSeqStart: 1,
  sourceSeqEnd: 1,
  startedAt: Date.now() - 2 * MINUTE,
  createdAt: Date.now() - 2 * MINUTE,
  kind: "work",
  workKind: "workflow",
  status: "pending",
  itemId: `item_${id}`,
  taskType: "local_bash",
  workflowName: null,
  model: null,
  taskStatus: "running",
  stoppable: false,
  workflow: null,
  usage: null,
  summary: null,
  error: null,
  script: null,
  completedAt: null,
  ...rest,
});

const agent = (index, phaseIndex, label, state, rest = {}) => ({
  index,
  label,
  state,
  model: "demo",
  attempt: 1,
  cached: false,
  lastProgressAt: Date.now(),
  phaseIndex,
  ...rest,
});

const SUITE_TURN = "turn_suite";

const works = {
  todos: {
    pendingTodos: {
      sourceSeq: 1,
      updatedAt: Date.now(),
      items: [
        ["Read the tokens from one place", "completed"],
        ["Add the dark set", "in_progress"],
        ["Keep the choice between visits", "pending"],
        ["Compare both themes page by page", "pending"],
      ].map(([text, status], index) => ({ id: `todo_${index}`, text, status })),
    },
  },
  workflow: {
    activeWorkflows: [
      task("review", {
        workflowName: "Theme review",
        description: "Reviews both themes",
        workflow: {
          phases: [
            { index: 1, title: "Collect" },
            { index: 2, title: "Review" },
          ],
          agents: [
            agent(1, 1, "Find the pages", "done"),
            agent(2, 2, "Contrast", "running", {
              lastToolSummary: "Reads cart.css",
            }),
            agent(3, 2, "Focus rings", "queued"),
          ],
        },
      }),
    ],
  },
  running: {
    activeThinking: {
      id: "thinking",
      text: "**Running checkout tests**\n\nWhat they say decides which part comes next.",
    },
  },
  command: {
    activeBackgroundCommands: [
      task("preview", { description: "Serve the preview", stoppable: true }),
    ],
  },
  output: {
    activeBackgroundCommands: [
      task("suite", {
        turnId: SUITE_TURN,
        description: "Run the whole suite",
        stoppable: true,
      }),
    ],
  },
  agents: {
    activeBackgroundCommands: [
      task("contrast", {
        taskType: "local_agent",
        description: "Check the contrast",
        model: "demo",
      }),
    ],
  },
};

function merged(parts) {
  const all = {};
  for (const [key, value] of parts.flatMap(Object.entries)) {
    all[key] = Array.isArray(value) ? [...(all[key] ?? []), ...value] : value;
  }
  return all;
}

const SUITE = "/demo/jobs/suite.output";
export const startOfJob = (threadId, turnId) =>
  turnId === SUITE_TURN
    ? { rows: [suiteBegan(threadId)], olderCursor: null }
    : null;
const suiteBegan = (threadId) => ({
  id: "suite_began",
  threadId,
  turnId: SUITE_TURN,
  sourceSeqStart: 1,
  sourceSeqEnd: 2,
  startedAt: Date.now() - 2 * MINUTE,
  createdAt: Date.now() - 2 * MINUTE,
  kind: "work",
  workKind: "command",
  status: "completed",
  callId: "suite_began",
  command: "npm test",
  description: null,
  cwd: "/demo",
  source: null,
  output: `Command running in background with ID: suite. Output is being written to: ${SUITE}. You will be notified when it completes.`,
  exitCode: 0,
  completedAt: Date.now() - 2 * MINUTE,
  approvalStatus: null,
  activityIntents: [],
});

export const outputAt = (path) =>
  path === SUITE ? "Collecting tests\ncart 9 of 14\ncheckout 3 of 8\n" : null;

const waiting = new Map();
const heard = [];
let count = 0;

export function restorePending() {
  waiting.clear();
  heard.length = 0;
}

function interaction(threadId, name) {
  count += 1;
  return {
    id: `pint_${count}`,
    threadId,
    turnId: "turn_1",
    origin: plugins[name]
      ? { kind: "plugin", ...plugins[name] }
      : {
          kind: "provider",
          providerId: "codex",
          providerThreadId: "p1",
          providerRequestId: `r${count}`,
        },
    status: "pending",
    statusReason: null,
    createdAt: Date.now() + count,
    resolvedAt: null,
    resolution: null,
    payload: payloads[name],
  };
}

function message(threadId, name) {
  count += 1;
  const { text, sendAt, ...rest } = queued[name];
  return {
    id: `qmsg_${count}`,
    origin: null,
    originPluginId: null,
    initiator: "user",
    senderThreadId: null,
    threadId,
    content: [{ type: "text", text, mentions: [] }],
    model: "demo",
    reasoningLevel: "medium",
    permissionMode: "full",
    serviceTier: "default",
    groupWithNext: false,
    sendAt: sendAt?.() ?? null,
    state: "queued",
    waitingOn: { kind: "thread-busy" },
    failureReason: null,
    payload: { kind: "inline" },
    systemNotice: null,
    editable: true,
    createdAt: Date.now(),
    updatedAt: Date.now(),
    ...rest,
  };
}

export function setPending(threadId, names) {
  const { asks = [], queue = [], work = [], rows = [], isBusy = false } = names;
  waiting.set(threadId, {
    isBusy,
    asks: asks.map((name) => interaction(threadId, name)),
    queue: queue.map((name) => message(threadId, name)),
    work: merged(work.map((name) => works[name] ?? {})),
    rows: rowsNamed(rows),
  });
  return [
    "interactions-changed",
    "queue-changed",
    "history-rewritten",
    "status-changed",
  ];
}

export function withBusy(value) {
  if (Array.isArray(value)) return value.map(withBusy);
  if (value === null || typeof value !== "object") return value;
  if (waiting.get(value.id)?.isBusy && value.runtime) {
    const runtime = { ...value.runtime, displayStatus: "active" };
    return { ...value, status: "active", runtime };
  }
  return Object.fromEntries(
    Object.entries(value).map(([key, inner]) => [key, withBusy(inner)]),
  );
}

export function timelineChange(threadId) {
  const { work, rows } = waiting.get(threadId);
  return (timeline) => {
    const more = rows(threadId, timeline.maxSeq);
    return {
      ...timeline,
      ...work,
      maxSeq: timeline.maxSeq + more.length,
      rows: [...timeline.rows, ...more],
    };
  };
}

export const endRun = (threadId) => {
  waiting.get(threadId).isBusy = false;
};

export const hasRows = (threadId) => waiting.has(threadId);

export const workOf = (threadId) => waiting.get(threadId)?.work ?? {};

export function countsOf(threadId) {
  const { queue = [], work = {} } = waiting.get(threadId) ?? {};
  const tasks = work.activeBackgroundCommands ?? [];
  const agents = tasks.filter(({ taskType }) => taskType === "local_agent");
  return {
    queuedWork: queue.length > 0 ? "waiting" : "none",
    activity: {
      activeWorkflowCount: work.activeWorkflows?.length ?? 0,
      activeBackgroundAgentCount: agents.length,
      activeBackgroundCommandCount: tasks.length - agents.length,
      activePlanModeCount: 0,
    },
  };
}

export const isPending = (threadId, path) =>
  waiting.has(threadId) &&
  (/^(interactions|queued-messages|background-tasks)/.test(path) ||
    (path === "send" && waiting.get(threadId).isBusy));

export const heardAnswers = () => heard;
export const hear = (entry) => heard.push(entry);

function changeQueue(thread, id, action, method, body) {
  const at = thread.queue.findIndex((entry) => entry.id === id);
  if (at < 0) return null;
  const [entry] = thread.queue.splice(at, 1);
  if (action === "order") {
    const next = body.nextQueuedMessageId;
    const place = thread.queue.findIndex((other) => other.id === next);
    thread.queue.splice(place < 0 ? thread.queue.length : place, 0, entry);
  } else if (method === "PATCH") {
    const { input, sendAt } = body;
    thread.queue.splice(at, 0, {
      ...entry,
      content: input ?? entry.content,
      ...(sendAt === undefined
        ? {}
        : {
            sendAt,
            waitingOn: { kind: sendAt === null ? "thread-busy" : "time" },
          }),
      updatedAt: Date.now(),
    });
  }
  return thread.queue;
}

export function answerPending(method, threadId, path, body) {
  const thread = waiting.get(threadId);
  if (!thread) return null;
  const [part, id, action] = path.split("/");
  if (method === "GET") {
    if (path === "interactions") return { body: thread.asks };
    return path === "queued-messages" ? { body: thread.queue } : null;
  }
  if (part === "send" || (part === "queued-messages" && !id)) {
    const text = body.input.map((piece) => piece.text ?? "").join("");
    if (part === "send") {
      heard.push({ sent: text, mode: body.mode, sendAt: body.sendAt });
      if (!body.sendAt && body.mode !== "queue-if-active")
        return { body: { ok: true, delivery: "sent" } };
      thread.queue.push({
        ...message(threadId, body.sendAt ? "later" : "next"),
        content: body.input,
      });
      return {
        body: { ok: true, delivery: "queued" },
        changes: ["queue-changed"],
      };
    }
    heard.push({ queued: text, sendAt: body.sendAt ?? null });
    const added = { ...message(threadId, "next"), content: body.input };
    thread.queue.push(added);
    return { body: added, changes: ["queue-changed"] };
  }
  if (part === "interactions" && action) {
    heard.push(action === "resolve" ? body : { [action]: body ?? null });
    thread.asks = thread.asks.filter((ask) => ask.id !== id);
    return { body: { ok: true }, changes: ["interactions-changed"] };
  }
  if (part === "background-tasks" && action === "stop") {
    heard.push({ stop: id });
    const rows = thread.work.activeBackgroundCommands ?? [];
    const activeBackgroundCommands = rows.filter((row) => row.itemId !== id);
    thread.work = { ...thread.work, activeBackgroundCommands };
    return { body: { ok: true }, changes: ["history-rewritten"] };
  }
  if (part !== "queued-messages" || !id) return null;
  if (id === "group-boundary") {
    heard.push(body);
    const last = body.expectedGroupedPrefixQueuedMessageIds.length - 1;
    thread.queue = thread.queue.map((entry, index) => ({
      ...entry,
      groupWithNext: index < last,
    }));
    return { body: thread.queue, changes: ["queue-changed"] };
  }
  if (action === "edit-hold") return { body: { ok: true, leaseMs: MINUTE } };
  heard.push({ [method]: action ?? "", ...body });
  const queue = changeQueue(thread, id, action, method, body);
  if (!queue) return { body: { code: "not_found" }, status: 404 };
  return { body: queue, changes: ["queue-changed"] };
}
