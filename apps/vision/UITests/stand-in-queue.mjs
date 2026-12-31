import { answerPending, hear, setPending } from "./stand-in-pending.mjs";
import { itemsOf, linkIn } from "./stand-in-decisions.mjs";
import { contextImage } from "./stand-in-pictures.mjs";
import { setFlock } from "./stand-in-threads.mjs";

const MINUTE = 60_000;
const TOGGLE = "thr_demo00000001";
const SECRET_THREAD = "thr_flock_cedar";

const week = [2, 3, 1.5, 4, 2, 6, 3, 2, 5, 8, 4, 3, 6, 9];
const paceOf = (place) =>
  week.map((_, day) =>
    (day * 7 + place * 5) % 11 === 0
      ? null
      : week[(day + place * 3) % week.length] *
        [0.2, 0.7, 1.4, 3, 8][place % 5],
  );

const NAMES = [
  ["Harbor", "active"],
  ["Cedar", "idle"],
  ["Fern", "active"],
  ["Quill", "idle"],
  ["Lantern", "idle"],
  ["Orchard", "idle"],
  ["Falcon", "idle"],
  ["Quartz", "active"],
  ["Tide", "idle"],
  ["Maple", "active"],
  ["Comet", "idle"],
  ["Willow", "idle"],
  ["Anchor", "active"],
  ["Saffron", "idle"],
];
const HEADLINES = [
  "Dark theme waits for a colour",
  "The upload is in review",
  "The guides are being read again",
  "Goes through the open issues",
];
const flock = NAMES.map(([name, status], place) => ({
  id: `thr_flock_${name.toLowerCase()}`,
  title: `${name} Coordinator`,
  status,
  age: 20 + place * 15,
  headline: HEADLINES[place % HEADLINES.length],
  openQuestions: 0,
  metrics: [2, 1, 0, 8, 1.2, 7],
  mttr: paceOf(place),
}));
const workers = [
  {
    id: "thr_flock_worker",
    title: "Clean the build cache",
    parent: "thr_flock_fern",
    age: 6,
  },
];

const plan = `# Split the editor into two packages

The editor takes 40 seconds to build, because everything is in one package.

1. Move the **text model** into a package of its own.
2. Let the toolbar talk to it only through \`EditorCommands\`.
3. Give the model tests of its own, without a browser.
4. Build both packages side by side.
5. Move the shared styles next to the toolbar.
6. Delete the old entry point.

| Package | Files | Builds in |
| --- | --- | --- |
| Model | 64 | 6 s |
| Toolbar | 41 | 9 s |`;

const command = `rm -rf ./build/cache ./build/previews
find ./build -name '*.map' -mtime +30 -print
du -sh ./build
node scripts/warm-cache.mjs --packages editor,toolbar,theme
node scripts/check-cache.mjs --report ./build/cache-report.json
git status --short ./build
echo "The cache is clean and warm again"`;

const option = (value, description = null, image = null) => ({
  value,
  label: value,
  description,
  image,
});
const question = (id, prompt, options, rest = {}) => ({
  id,
  prompt,
  multiSelect: false,
  allowFreeText: true,
  options: options.map((label) => ({ value: label, label })),
  ...rest,
});

const entry = (name, kind, minutes, text, fields = {}) => {
  const threadId = `thr_flock_${name.toLowerCase()}`;
  return {
    id: `${kind}:${threadId}:${minutes}`,
    kind,
    threadId,
    projectId: "proj_demo00000001",
    projectName: "demo-app",
    title: `${name} Coordinator`,
    coordinator: { threadId, title: `${name} Coordinator` },
    since: Date.now() - minutes * MINUTE,
    text,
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
    ...fields,
  };
};
const onCard = (itemId) => ({ source: { type: "card", itemId } });
const asked = (interactionId, via) => ({
  source: { type: "interaction", interactionId, via },
});

const everything = () => {
  setPending(SECRET_THREAD, { asks: ["secret"] });
  const [secret] = answerPending("GET", SECRET_THREAD, "interactions").body;
  return [
    entry("Orchard", "stuck", 48, "Main fails, 4 workers have stopped", {
      short: "Main fails",
      detail: "The type check fails since #87. I'll look at the imports next.",
      detailLinks: linkIn(
        "The type check fails since #87.",
        "#87",
        "https://github.com/example/demo-app/pull/87",
      ),
    }),
    entry("Harbor", "question", 31, "Which teal for the dark theme?", {
      ...onCard("q1"),
      threadId: TOGGLE,
      title: "Add a dark mode toggle",
      short: "Which teal?",
      detail: "The toggle works in all browsers. Two choices are left.",
      options: [
        option("Teal #14B8A6", "Reads well on black, also when small", "a.png"),
        option("Mint #5AD8B4", "Lighter, and softer in the charts", "b.png"),
        option("Petrol #0F766E", "Darker, close to the logo", "c.png"),
      ],
      recommended: "Teal #14B8A6",
      allowsText: true,
      waiting: 2,
    }),
    entry("Falcon", "question", 22, "When does release 3.2 go out?", {
      ...asked("int_release", "respond"),
      short: "Release 3.2",
      questions: [
        question("day", "When does release 3.2 go out?", [
          "Tuesday (Recommended)",
          "Thursday",
        ]),
        question(
          "places",
          "Where do we announce it?",
          ["Blog", "Newsletter", "Changelog"],
          { multiSelect: true },
        ),
        question("names", "Whom should the notes thank?", []),
      ],
      waiting: 1,
    }),
    entry("Cedar", "secret", 18, "Lets the shop take test payments.", {
      ...asked(secret.id, "respond"),
      short: "PAYMENTS_TOKEN",
      detail: "PAYMENTS_TOKEN: Test key of the payment service",
    }),
    entry("Fern", "approval", 6, "Run this command?", {
      ...asked("int_command", "resolve"),
      threadId: "thr_flock_worker",
      title: "Clean the build cache",
      detail: command,
      options: [
        { value: "allow", label: "Allow once" },
        { value: "allowAlways", label: "Always allow in this thread" },
        { value: "deny", label: "Don't allow" },
      ],
    }),
    entry("Quill", "plan", 5, "Split the editor into two packages", {
      ...asked("int_plan", "resolve"),
      short: "Split the editor",
      detail: plan,
      options: [
        { value: "allow", label: "Start" },
        { value: "deny", label: "Keep planning" },
      ],
      allowsText: true,
    }),
    entry("Harbor", "question", 4, "Should the cart keep coupons?", {
      ...onCard("q7"),
      short: "Keep coupons?",
      options: [option("Keep them for a day"), option("Forget them")],
      recommended: "Keep them for a day",
      allowsText: true,
    }),
    entry("Lantern", "ready", 40, "Publish the new guide for beginners", {
      ...onCard("n1"),
      short: "Docs can go out",
      allowsText: true,
    }),
    entry("Harbor", "loose", 90, "Look at the chart labels by eye", {
      ...onCard("l1"),
      id: "loose:labels",
    }),
    entry("Cedar", "loose", 80, "Tell the support team about the new fees", {
      ...onCard("l2"),
      id: "loose:fees",
      links: linkIn(
        "Tell the support team about the new fees",
        "new fees",
        "https://example.com/fees",
      ),
    }),
    entry("Lantern", "loose", 70, "Take the old handbook off the shelf", {
      ...onCard("l3"),
      id: "loose:handbook",
    }),
  ];
};

const longQuestion = () =>
  entry(
    "Willow",
    "question",
    12,
    "The export writes one file per month. Some readers want a single file, others open them one by one. Which way should the export go from now on?",
    {
      ...onCard("q9"),
      options: [
        option("Keep one file per month, as it is"),
        option("One file for all, with the months as chapters"),
      ],
      recommended: "One file for all, with the months as chapters",
      allowsText: true,
      waiting: 3,
    },
  );

const pictured = (name, minutes, text, pictures, fields = {}) =>
  entry(name, "question", minutes, text, {
    ...onCard("q0"),
    contextImages: pictures.map(contextImage),
    options: [option("Approve"), option("Not yet")],
    recommended: "Approve",
    allowsText: true,
    ...fields,
  });

const aboutPictures = () => [
  pictured("Quill", 30, "Is the new start page right?", ["home-light"]),
  pictured("Willow", 20, "Can these three screens go out?", [
    "home-light",
    "phone-light",
    "home-dark",
  ]),
  pictured("Maple", 10, "Does the lost sketch still count?", ["lost"]),
  pictured("Comet", 5, "Which icon suits this page?", ["home-light"], {
    options: [option("Teal", null, "a.png"), option("Blue", null, "b.png")],
    recommended: "Teal",
  }),
];

const beginnings = {
  pictures: aboutPictures,
  queue: everything,
  things: () => everything().filter(({ kind }) => kind === "loose"),
  long: () => [longQuestion()],
};

let mode = "lists";
let entries = [];
let held = [];
const putOff = new Set();

export function setWaiting(next = "lists") {
  mode = next;
  held = [];
  putOff.clear();
  setFlock(hasQueue() ? flock : [], hasQueue() ? workers : []);
  entries = beginnings[mode]?.() ?? [];
}

const hasQueue = () => mode === "calm" || mode in beginnings;
export const hasPlugin = () => mode !== "none";
export const hasVoice = () => mode !== "calm";

const isOnHand = ({ id, kind, source, threadId }) => {
  if (held.some((answer) => answer.entryId === id)) return false;
  if (source.type !== "interaction") return !putOff.has(threadId);
  if (kind !== "secret") return true;
  return answerPending("GET", threadId, "interactions").body.length > 0;
};

const isPutOff = ({ until, sendsAt }) => until && sendsAt < Date.now();
const laterThings = () =>
  held.filter(isPutOff).map(({ entryId, until }) => ({
    ...entries.find(({ id }) => id === entryId),
    until,
  }));

const listQueue = () => ({
  entries: entries.filter(isOnHand),
  later: laterThings(),
  held: held.filter((answer) => !isPutOff(answer)),
  coordinators: {
    total: flock.length,
    working: flock.filter(({ status }) => status === "active").length,
  },
  pulls: { open: 28, draft: 14, failing: 2 },
  issues: 112,
  mergedLastHour: mode === "calm" ? 3 : null,
  generatedAt: Date.now(),
});

const answerQueue = ({ holdSeconds, ...input }) => {
  hear({ queue: input });
  const found = entries.find(({ id }) => id === input.entryId);
  if (!found) return { ok: false, reason: "Nothing waits here any more." };
  const answerId = `held_${input.entryId}`;
  const sendsAt = Date.now() + holdSeconds * 1000;
  const { entryId, action: label, until } = input;
  const { threadId } = found;
  held.push({ answerId, entryId, threadId, label, sendsAt, until });
  return { ok: true, answerId, sendsAt };
};

const undoAnswer = ({ answerId }) => {
  hear({ undone: answerId });
  held = held.filter((answer) => answer.answerId !== answerId);
  return { ok: true };
};

export const contextPath = (threadId, itemId, index) => {
  const asked = [
    ...entries.filter(
      (one) => one.threadId === threadId && one.source.itemId === itemId,
    ),
    ...itemsOf(threadId).filter(({ id }) => id === itemId),
  ];
  return asked.find((one) => one.contextImages?.[index])?.contextImages[index]
    .image;
};

const queueAnswers = { listQueue, answerQueue, undoAnswer };

export const answerOf = (method, usual) => {
  if (!hasPlugin()) return undefined;
  if (!hasQueue()) return usual;
  if (queueAnswers[method]) return queueAnswers[method];
  return (input) => {
    if (method === "snooze" || method === "quickSnooze")
      putOff.add(input.threadId);
    if (method === "unsnooze") putOff.delete(input.threadId);
    if (method === "clearCard")
      entries = entries.filter(
        ({ source, threadId }) =>
          source.type !== "card" || threadId !== input.threadId,
      );
    if (method === "actOnCard" && ["reopen", "now"].includes(input.action)) {
      hear({
        [input.action === "now" ? "returned" : "reopened"]: input.itemId,
      });
      held = held.filter(
        ({ entryId }) =>
          entries.find(({ id }) => id === entryId)?.source.itemId !==
          input.itemId,
      );
      return { ok: true };
    }
    return usual?.(input);
  };
};
