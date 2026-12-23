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
};

const queued = {
  next: { text: "Then check the contrast of the links" },
  later: {
    text: "Post the result in the release thread",
    waitingOn: { kind: "time" },
    sendAt: () => Date.now() + 90 * MINUTE,
  },
  failed: { text: "Deploy a preview", failureReason: "The host is offline" },
};

const waiting = new Map();
const heard = [];
let count = 0;

function interaction(threadId, name) {
  count += 1;
  return {
    id: `pint_${count}`,
    threadId,
    turnId: "turn_1",
    origin: {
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

export function setPending(threadId, { asks = [], queue = [] }) {
  waiting.set(threadId, {
    asks: asks.map((name) => interaction(threadId, name)),
    queue: queue.map((name) => message(threadId, name)),
  });
  return ["interactions-changed", "queue-changed"];
}

export const isPending = (threadId, path) =>
  waiting.has(threadId) && /^(interactions|queued-messages)/.test(path);

export const heardAnswers = () => heard;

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
  if (part === "interactions" && action === "resolve") {
    heard.push(body);
    thread.asks = thread.asks.filter((ask) => ask.id !== id);
    return { body: { ok: true }, changes: ["interactions-changed"] };
  }
  if (part !== "queued-messages" || !id) return null;
  if (action === "edit-hold") return { body: { ok: true, leaseMs: MINUTE } };
  heard.push({ [method]: action ?? "", ...body });
  const queue = changeQueue(thread, id, action, method, body);
  if (!queue) return { body: { code: "not_found" }, status: 404 };
  return { body: queue, changes: ["queue-changed"] };
}
