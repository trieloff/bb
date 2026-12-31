import { contextImage } from "./stand-in-pictures.mjs";

const MINUTE = 60_000;
const project = { projectId: "proj_demo00000001", projectName: "demo-app" };

export const linkIn = (text, words, url) => [
  { at: text.indexOf(words), length: words.length, url },
];

const summary = "The toggle works in all browsers. Two choices are left.";
const contrast = "Check the contrast of the chart labels by eye";

const about = (threadId, title, minutes, fields) => ({
  threadId,
  ...project,
  title,
  at: Date.now() - minutes * MINUTE,
  ...fields,
});

const waiting = () => ({
  failed: [
    about("thr_live_2", "Upgrade the iOS build", 12, {
      detail: "The provider ended the turn: usage limit reached.",
      archived: false,
      parentTitle: "Release Agent",
    }),
  ],
  questions: [
    about("thr_live_1", "Review the release notes", 3, {
      interactionId: "int_1",
      via: "resolve",
      questions: [
        {
          id: "tone",
          prompt: "Should the notes name the people who reported the bugs?",
          multiSelect: false,
          allowFreeText: true,
          options: [
            { value: "yes", label: "Yes, by handle (Recommended)" },
            { value: "no", label: "No names" },
          ],
        },
      ],
    }),
    about("thr_live_0", "Migrate billing to the new API", 9, {
      interactionId: "int_2",
      via: "respond",
      questions: [
        {
          id: "plans",
          prompt: "Which plans move first?",
          multiSelect: true,
          allowFreeText: false,
          options: [
            { value: "free", label: "Free" },
            { value: "team", label: "Team" },
            { value: "business", label: "Business" },
          ],
        },
        {
          id: "when",
          prompt: "When may it start?",
          multiSelect: false,
          allowFreeText: true,
          options: [
            { value: "now", label: "Right away" },
            { value: "weekend", label: "At the weekend" },
          ],
        },
      ],
    }),
  ],
  approvals: [],
  cards: [
    about("thr_demo00000001", "Add a dark mode toggle", 25, {
      summary,
      summaryLinks: linkIn(
        summary,
        "all browsers",
        "https://example.com/browsers",
      ),
      items: [
        {
          id: "q1",
          kind: "question",
          text: "Which colour should the new icon have?",
          options: ["Teal", "Blue", "Pink"],
          recommended: "Teal",
          images: ["teal.png", "blue.png", "pink.png"],
          state: "open",
        },
        {
          id: "q2",
          kind: "question",
          text: "Should the toggle follow the system until someone changes it?",
          contextImages: [contextImage("home-dark")],
          options: ["Follow the system", "Start light"],
          recommended: "Follow the system",
          state: "open",
        },
        {
          id: "n1",
          kind: "next",
          text: "Merge the pull request and deploy it to staging",
          state: "open",
        },
        {
          id: "l1",
          kind: "loose",
          text: contrast,
          links: linkIn(contrast, "contrast", "https://example.com/contrast"),
          state: "open",
        },
        {
          id: "l2",
          kind: "loose",
          text: "Try the toggle on a phone that is set to change at sunset, and see whether the page follows",
          state: "open",
        },
        {
          id: "l3",
          kind: "loose",
          text: "Tell the support team",
          state: "open",
        },
      ],
    }),
    about("thr_coordinator_0", "Webshop Coordinator", 48, {
      summary: "The triage plan for the open issues needs two answers.",
      items: [
        {
          id: "q1",
          kind: "question",
          text: "Close the issues nobody answered for a year?",
          options: ["Close them", "Ask once more first", "Leave them"],
          recommended: "Ask once more first",
          state: "open",
        },
        {
          id: "l1",
          kind: "loose",
          text: "Two reports have no steps to reproduce",
          state: "open",
        },
      ],
    }),
  ],
  stalled: [
    about("thr_live_4", "Profile the slow dashboard", 95, {
      excerpt: "I'm recording a trace of the first load now.",
    }),
  ],
  unread: [
    about("thr_live_3", "Write onboarding docs", 140, {
      excerpt:
        "The guide covers signing up, inviting a team and the first project. The screenshots show the old sidebar, so they need another round.",
    }),
  ],
  fyi: [{ threadId: "thr_demo00000003", title: "Speed up the search index" }],
});

let inbox = waiting();
let leftOut = [];
export const restoreDecisions = () => {
  inbox = waiting();
  leftOut = [];
};

const outputs = {
  thr_demo00000001: `The toggle is in, and it works in every browser I tried. It sits in the header next to the search field and remembers what you chose.

**What I changed**

- \`ThemeToggle.tsx\` has the button and its three icons.
- \`theme.css\` has a second set of colours, which the charts use as well.
- The page no longer flashes white while it loads. It used to wait for the script that reads your choice, and now that comes with the page itself, before anything is drawn.
- **Charts:** the labels were too faint on black, so they are a shade lighter there. Have a look at them by eye, as no test can tell whether they are pleasant to read.

**Checks**

| Browser | Light | Dark |
| --- | --- | --- |
| Safari | passes | passes |
| Firefox | passes | passes |
| Chrome | passes | passes |

I'd follow the system until someone changes it. Most visitors never touch the setting, and their devices already know what they like.`,
  thr_live_3: `The guide covers signing up, inviting a team and the first project.

The screenshots show the old sidebar, so they need another round. I can take them again once the new one is released.

1. Signing up takes three steps now instead of five.
2. Inviting a team has a page of its own.
3. The first project starts from a template.`,
  thr_live_0: `Billing can move plan by plan. The free plan has no invoices, so nothing can go wrong there. The weekend has the least traffic.`,
};
export const outputOf = (threadId) => ({ output: outputs[threadId] ?? null });

const LISTS = Object.keys(inbox);
export const drop = (threadId, lists = LISTS) => {
  for (const list of lists)
    inbox[list] = inbox[list].filter((entry) => entry.threadId !== threadId);
  return { ok: true };
};

export const leaveCardOut = (threadId) => {
  leftOut.push(...inbox.cards.filter((entry) => entry.threadId === threadId));
  return drop(threadId, ["cards"]);
};
export const itemsOf = (threadId) => cardOf(threadId)?.items ?? [];
const cardOf = (threadId) =>
  [...inbox.cards, ...leftOut].find((entry) => entry.threadId === threadId);
export const notesOf = (threadId) => {
  const card = cardOf(threadId);
  if (!card) return {};
  const { at: postedAt, summary, summaryLinks, items } = card;
  return {
    decisionCard: { version: 1, postedAt, summary, summaryLinks, items },
  };
};

const OUTCOMES = {
  answer: "answered",
  run: "sent",
  handBack: "handedBack",
  done: "done",
  reopen: "open",
};

export const decisionAnswers = {
  listDecisions: () => ({
    ...inbox,
    idleMinutes: 60,
    generatedAt: Date.now(),
  }),
  actOnCard({ threadId, itemId, action, answer }) {
    const item = cardOf(threadId)?.items.find((entry) => entry.id === itemId);
    if (!item) return { ok: false, reason: "This card is gone." };
    item.state = OUTCOMES[action];
    if (answer) item.answer = answer;
    return { ok: true };
  },
  clearCard: ({ threadId }) => drop(threadId, ["cards"]),
  answerInteraction: ({ threadId }) => drop(threadId, ["questions"]),
  dismissFailure: ({ threadId }) => drop(threadId, ["failed"]),
  retryThread: () => ({ ok: false, reason: "The usage limit still holds." }),
  continueThread: ({ threadId }) => drop(threadId, ["stalled"]),
  markThreadsRead({ threadIds }) {
    for (const id of threadIds) drop(id, ["unread", "stalled", "fyi"]);
    return { ok: true };
  },
};

export const decisionImage = (index) =>
  `/icon-192-${["teal", "blue", "pink"][index]}.png`;
