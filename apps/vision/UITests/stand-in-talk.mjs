import { hear } from "./stand-in-pending.mjs";
import { contextImage, sketch } from "./stand-in-pictures.mjs";

const coordinator = (threadId, title) => ({ threadId, title });

let askedAt = Date.now();

const entry = (id, kind, threadId, minutes, fields) => ({
  id,
  kind,
  threadId,
  projectId: "proj_demo00000001",
  projectName: "demo-app",
  short: null,
  detail: null,
  contextImages: [],
  options: [],
  recommended: null,
  multiSelect: false,
  allowsText: false,
  waiting: 0,
  questions: null,
  source: { type: "thread" },
  since: askedAt - minutes * 60_000,
  ...fields,
});

const entries = () => [
  entry("talk-teal", "question", "thr_demo00000001", 4, {
    title: "Add a dark mode toggle",
    coordinator: coordinator("thr_coordinator_0", "Harbor Coordinator"),
    text: "Which colour should the new icon have?",
    short: "Which colour?",
    contextImages: isPictured ? [sketch, contextImage("phone-light")] : [],
    options: ["Teal #12A594", "Blue #1FA2C9", "Pink #D6409F"].map(
      (label, index) => ({
        value: label.split(" ")[0],
        label,
        description: null,
        image: ["teal.png", "blue.png", "pink.png"][index],
      }),
    ),
    recommended: "Teal",
    allowsText: true,
    waiting: 3,
    source: { type: "card", itemId: "q1" },
  }),
  entry("talk-key", "secret", "thr_demo00000002", 9, {
    title: "Fix the flaky checkout test",
    coordinator: coordinator("thr_coordinator_1", "Cedar Coordinator"),
    text: "Key for the payment tests",
    source: { type: "interaction", interactionId: "int_secrets" },
  }),
];

let isOn = false;
let isPictured = false;
let answered = new Map();

export function setTalk(isWanted, hasPictures = false) {
  isOn = isWanted;
  askedAt = Date.now();
  isPictured = hasPictures;
  answered = new Map();
}

export const talkContextPath = (threadId, itemId, index) =>
  isOn
    ? entries().find(
        (one) => one.threadId === threadId && one.source.itemId === itemId,
      )?.contextImages[index]?.image
    : undefined;

const answers = {
  listQueue: () => ({
    entries: entries().filter(({ id }) => ![...answered.values()].includes(id)),
    held: [],
    coordinators: { total: 12, working: 9 },
    pulls: null,
    issues: null,
    mergedLastHour: 3,
    generatedAt: Date.now(),
  }),
  answerQueue(answer) {
    hear({ queue: "answer", ...answer });
    const answerId = `answer-${answered.size + 1}`;
    answered.set(answerId, answer.entryId);
    return { ok: true, answerId, sendsAt: Date.now() + 5000 };
  },
  undoAnswer({ answerId }) {
    hear({ queue: "undo", answerId });
    answered.delete(answerId);
    return { ok: true };
  },
};

export const queueAnswer = (method) => (isOn ? answers[method] : undefined);

function pretendCall() {
  const app = window.bb && window.bb.native && window.bb.native.voice;
  const toolbar = window.bb && window.bb.native && window.bb.native.toolbar;
  if (!app || !toolbar) return;
  const HARBOR = { threadId: "thr_demo00000001", entryId: "talk-teal" };
  const CEDAR = { threadId: "thr_demo00000002", entryId: "talk-key" };
  const idle = {
    state: "idle",
    muted: false,
    reason: null,
    needsSettings: false,
    hangsUpAt: null,
    provider: "Pretend",
    spend: null,
    subject: null,
    lines: [],
    answers: [],
  };
  let call = idle;
  let lineCount = 0;
  let removeButton = null;
  const change = (next) => {
    call = { ...call, ...next };
    if (call.state === "idle" || call.state === "failed") {
      removeButton ??= toolbar.set("voice", {
        title: "Talk to DoubbleV",
        symbol: "waveform",
        onSelect: () => controls.start(),
      });
    } else {
      removeButton?.();
      removeButton = null;
    }
    app.update(call);
  };
  const say = (role, text, next) => {
    lineCount += 1;
    const line = { id: `line-${lineCount}`, role, text, ok: true };
    change({ lines: [...call.lines, line], ...next });
  };
  const decide = (method, body) =>
    fetch(`/stand-in/queue/${method}`, {
      method: "POST",
      body: JSON.stringify(body),
    }).then((response) => response.json());
  const goOn = (label) =>
    say(
      "agent",
      `${label} is on its way. Next, Cedar needs a key. I can’t take that by voice.`,
      { state: "speaking", subject: CEDAR },
    );
  const controls = {
    version: 1,
    start() {
      change({ ...idle, state: "connecting" });
      setTimeout(() => {
        const seconds = { seconds: 134, cost: 0.11, perMinute: 0.05 };
        change({ spend: { at: Date.now(), weekBefore: 1.79, ...seconds } });
        say(
          "agent",
          "Harbor asks which colour the new icon should have. It suggests Teal, and three workers wait.",
          { state: "speaking", subject: HARBOR },
        );
        app.setLevels({ input: 0, output: 0.6 });
      }, 200);
    },
    setMuted: (muted) => change({ muted }),
    hangUp: () => change(idle),
    dismiss: () => change(idle),
    sendText(text) {
      say("user", text, { state: "thinking" });
      if (text === "Break off") {
        change({
          ...idle,
          state: "failed",
          reason: "The key for the voice isn’t valid any more.",
          needsSettings: true,
        });
        return true;
      }
      if (text === "Hush") {
        const hangsUpAt = Date.now() + 230_000;
        change({ state: "listening", subject: null, hangsUpAt });
        return true;
      }
      const answer = {
        entryId: "talk-teal",
        action: "answer",
        values: ["Teal"],
      };
      void decide("answerQueue", answer).then(({ answerId }) => {
        const undoUntil = Date.now() + 20_000;
        const given = {
          id: answerId,
          entryId: "talk-teal",
          label: "Teal",
          to: "Harbor",
          undoUntil,
        };
        change({ answers: [given] });
        goOn("Teal");
      });
      return true;
    },
    undo(answerId) {
      void decide("undoAnswer", { answerId }).then(() => {
        change({ answers: [], subject: HARBOR });
        say("action", "Took back Teal");
      });
    },
    noteAnswer(_entryId, label, isUndone) {
      if (isUndone)
        say("action", `You took back: ${label}`, { subject: HARBOR });
      else goOn(label);
    },
    voices: async () => ({
      provider: "pretend",
      chosen: "ash",
      voices: [
        { id: "ash", name: "Ash", language: null },
        { id: "sage", name: "Sage", language: null },
      ],
    }),
    setVoice: async () => {},
    openSettings: () => {
      location.href = "/settings";
    },
  };
  document.addEventListener("visibilitychange", () => {
    if (!document.hidden || ["idle", "failed"].includes(call.state)) return;
    const reason = "The page left the window, and its microphone went off.";
    change({ ...idle, state: "failed", reason });
  });
  app.attach(controls);
  change(idle);
}

export const talkPlugin = () =>
  isOn
    ? `<script>addEventListener("DOMContentLoaded", ${pretendCall});</script>`
    : null;
