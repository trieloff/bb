import { setTimeout } from "node:timers/promises";
import { calls } from "./stand-in-calls.mjs";
import { looks } from "./stand-in-looks.mjs";
import { pictureAt } from "./stand-in-pictures.mjs";
import { surfaceAnswers } from "./stand-in-surfaces.mjs";
import { tableAnswers } from "./stand-in-tables.mjs";

const page = `<main style="padding: 20px; display: grid; gap: 14px">
  <h2 style="margin: 0; font-size: 20px">Contrast before and after</h2>
  ${[
    ["Links", 3.1, 5.4],
    ["Chart labels", 2.6, 4.9],
    ["Buttons", 4.4, 7.2],
  ]
    .map(
      ([name, before, after]) => `<div>
    <div style="display: flex; justify-content: space-between"><span>${name}</span>
      <b>${before} → ${after}</b></div>
    <div style="height: 10px; border-radius: 5px; background: color-mix(in srgb, currentColor 14%, transparent)">
      <div style="height: 10px; border-radius: 5px; width: ${after * 12}%; background: #4b4edb"></div>
    </div></div>`,
    )
    .join("\n")}
  <button onclick="this.textContent = 'Shown'">Show the pages</button>
</main>`;

const BROWSER = "0b8f6a52-3c1d-4e7f-9a20-5d6c7b8e9f01";
const TOUR = "0b8f6a52-3c1d-4e7f-9a20-5d6c7b8e9f02";

const answers = {
  code: [
    "`AB12-34CD` is the code to enter at [GitHub](https://github.com/login/device). Once you approve it, `harbor/docs` is next.",
    "It writes to `~/Library/Logs/my-sync/this-is-the-last-run.log`, and you can start it yourself:",
    "```sh\ngh workflow run sync.yml --ref main --field reason='A line that is wider than any phone'\n```",
    "| Job | Command |\n| --- | --- |\n| Sync | `pnpm run sync` |\n| Tests | `pnpm exec turbo run test` |",
  ].join("\n\n"),
  ...surfaceAnswers,
  ...tableAnswers,
  news: `The dark theme is on every page now, and all the checks pass. I went through the pages one by one and compared the contrast before and after: links, chart labels and buttons are all above what the guidelines ask for.

The charts took the longest. Their labels were drawn with a fixed colour, so I moved them to the same tokens as the text, and they follow the theme from now on.

One thing is left for you: the icon in the header works in teal, blue and pink, and I'd like you to choose.`,
  page: `Here is how the contrast changed:\n\n\`\`\`inline-vis\n${page}\n\`\`\`\n\nThe whole report is in the thread's folder:\n\n::inline-vis{file=report.md source=thread-storage}`,
  browser: `I open the shop in a browser and try the cart there.\n\n::browser-preview{session="${BROWSER}"}\n\nThe cart keeps its coupons.`,
  tour: `I go through the shop as a customer would.\n\n::browser-preview{session="${TOUR}"}`,
  models: `Both as solids:\n\n![The lamp](/demo/pictures/lamp.glb)\n![The crate](/demo/pictures/crate.glb)\n\nThe lid comes next.`,
  compared: `Here is the home page in both themes:

![Light](/demo/pictures/home-light.png)
![Dark](/demo/pictures/home-dark.png)

The labels are easy to read in both.`,
  shared: `The preview runs. Open [the shop with the dark theme](https://demo--4631.example.com/cart) to try it.`,
  linked: `[The cart in the light](/demo/pictures/phone-light.png)`,
  report: `The coupons stay in the cart now, also after signing in. It's tested and yours to release.

They were lost because \`mergeCarts\` kept only the goods of the two carts. It now takes the coupons along, and drops those that have ended.

## What changed

- **Merging:** the newer coupon wins if both carts have one of a kind. The rule is in \`cart/coupons.ts\`.
- **Old carts:** 214 of them had a coupon twice. I corrected them and kept a copy in \`carts-backup.json\`.
- **Tests:** 17 new ones, see [the pull request](https://github.com/example/shop/pull/214).

## Before you release

1. **Try it on a phone.** The code is in a drawer there, which opens slowly.
2. **Tell support.** They may still hear from people whose coupon is gone.

| Cart | Before | Now |
| --- | ---: | ---: |
| Signed in | 61 % | 100 % |
| Guest | 98 % | 100 % |

> A coupon is worth nothing if it has to be typed twice.

\`\`\`ts
const coupons = unique([...theirs.coupons, ...ours.coupons]);
\`\`\``,
  links: `The theme is ready to be merged:

https://github.com/example/shop/pull/214

I followed [the guide on contrast](https://example.com/guides/contrast) and took the colours from [this palette](https://example.org/palette). How it turned out is in [the measurements](https://example.net/measurements), and the old notes are at https://example.net/notes.`,
  kinds: `What I read before I started:

- https://x.com/mira_example/status/1001
- https://x.com/jon_sample/status/1002
- https://x.com/jon_sample/status/1003
- https://github.com/example/shop/pull/215
- https://github.com/example/shop/issues/198
- https://github.com/example/shop/issues/198#issuecomment-77
- https://github.com/example/shop/actions/runs/9001
- https://github.com/example/shop/blob/main/src/basket.ts#L41-L46
- https://github.com/example/shop/commit/4f2a91c
- https://github.com/example/shop/releases/tag/v2.4.0
- https://github.com/example/shop
- https://developer.apple.com/documentation/swiftui/view/task
- https://example.com/account/orders`,
  standings: `How the rest of it stands:

- https://github.com/example/shop/pull/216
- https://github.com/example/shop/pull/217
- https://github.com/example/shop/pull/212
- https://github.com/example/shop/pull/209
- https://github.com/example/shop/issues/197
- https://github.com/example/shop/issues/186`,
};

const faults = [
  "Error: You have exceeded your monthly quota (Request ID: A1B2:3C4D5E:6F7A8B:9C0D1E:2F3A4B5C)",
  "You've hit your weekly limit · resets Nov 9 at 12am (Europe/Berlin)",
  "Failed to authenticate: this login reached its time limit. Run `claude auth login` to sign in again.",
  "API Error: Can't reach the API server — check your internet or DNS (ENOTFOUND)",
  "Error: The picture is larger than this model takes.",
];

const letters = [
  [
    "thr_child_0",
    "The invoices are moved. All 214 of them have the same totals as before.",
  ],
  [
    "thr_child_1",
    `**The tax rates are right for all countries but one.** The old table has two rates for Norway:

- 25 % since 2005
- 24 % in the receipts of 2004

I followed [the guide](https://example.com/guides/contrast). Should I ask support which one they want?`,
  ],
  ["thr_live_4", "The dashboard loads in 0.8 s now, down from 4.1 s."],
];

const automated = {
  callback:
    "Callback: the nightly run is green again. Look at the two pages that took longest, and tell the others when the pull request can go in.",
  snooze:
    "Your snooze has ended. At 20:00 you snoozed this thread, while you waited on something outside it.\n\nCheck whether what you were waiting for has happened.",
  pull: "GitHub pull request #214 changed while this thread was snoozed.\nAdd a dark theme to the settings\nhttps://github.com/example/shop/pull/214\n\nWhat changed:\n- checks FAILURE → SUCCESS\n- new review from example (APPROVED)\n\nPlease inspect the pull request and continue any work this update unblocks.",
};

const base = (threadId, seq, at) => ({
  id: `stand_in_row_${seq}`,
  threadId,
  turnId: "turn_stand_in",
  sourceSeqStart: seq,
  sourceSeqEnd: seq,
  startedAt: at,
  createdAt: at,
  kind: "conversation",
  messageSeq: seq,
  attachments: null,
});

const answer = (text) => ({ role: "assistant", text, turnRequest: null });

export const quietTimeline = ({ id, latestAttentionAt }, text) => ({
  contextBoundarySeq: null,
  completedTurnDisplay: "flat",
  maxSeq: 1,
  tag: `stand-in:${id}:1`,
  activePromptMode: null,
  activeThinking: null,
  activeWorkflows: [],
  activeBackgroundCommands: [],
  pendingSteers: [],
  pendingTodos: null,
  extensionStates: {},
  providerCommands: null,
  sessionOptions: null,
  modelFallback: null,
  contextWindowUsage: null,
  timelinePage: {
    returnedSegmentCount: 1,
    olderCursor: null,
    historySnapshot: "stand-in",
    olderRowsSourceSeqEnd: null,
  },
  rows: text ? [{ ...base(id, 1, latestAttentionAt), ...answer(text) }] : [],
});

const letter = ([senderThreadId, text]) => ({
  role: "user",
  text,
  mentions: [],
  initiator: "agent",
  senderThreadId,
  systemMessageKind: "unlabeled",
  systemMessageSubject: null,
  turnRequest: { isGrouped: false, kind: "message", status: "accepted" },
});

const said = (text) => ({
  ...letter([null, text]),
  initiator: "user",
});

const sent = {
  ...said("This is how it looks on my phone."),
  attachments: {
    webImages: 0,
    localImages: 2,
    localFiles: 0,
    imageUrls: [],
    localImagePaths: [
      "/demo/pictures/phone-light.png",
      "/demo/pictures/phone-dark.png",
    ],
    localFilePaths: [],
    localFileDetails: [],
  },
};

function rowsOf(name) {
  if (name === "mail") return letters.map(letter);
  if (name === "sent") return [sent];
  if (name === "fault") return [answer(faults[0])];
  if (name === "faults") return faults.map(answer);
  if (automated[name]) return [said(automated[name])];
  if (looks[name]) return looks[name]();
  return calls[name] ?? [answer(answers[name])];
}

export function rowsNamed(names) {
  const at = Date.now();
  const rows = names.flatMap(rowsOf);
  return (threadId, after) =>
    rows.map((row, index) => {
      const place = base(threadId, after + index + 1, at + index);
      if (!row.contentDeferred) return { ...place, ...row };
      wholeRows.set(row.callId, { ...place, ...row, contentDeferred: false });
      return { ...place, ...row, output: "" };
    });
}

const wholeRows = new Map();

export function detailOf(callId) {
  const row = wholeRows.get(callId);
  return row ? { rows: [row], olderCursor: null } : null;
}

const shop = [
  { title: "The shop", path: "cart", look: "home-light" },
  { title: "The shop at night", path: "night", look: "home-dark" },
  { title: "Beans", path: "beans", look: "home-light" },
  { title: "Checkout", path: "checkout", look: "home-dark" },
];

export const browserAnswers = {
  preview: async ({ sessionId, afterSequence }) => {
    if (afterSequence > 0) await setTimeout(1000);
    const page = (sessionId === TOUR ? shop : shop.slice(0, 1))[afterSequence];
    return {
      session: { id: sessionId, backend: "local", state: "ready" },
      frame: page
        ? {
            sequence: afterSequence + 1,
            data: pictureAt(`/demo/pictures/${page.look}.png`).toString(
              "base64",
            ),
            title: page.title,
            url: `https://example.com/${page.path}`,
          }
        : null,
    };
  },
};

export const previews = {
  preparePreview: ({ file }) =>
    file === "report.md"
      ? {
          kind: "markdown",
          content:
            "# Contrast\n\nAll pages were measured in both themes.\n\n- Links: 5.4\n- Chart labels: 4.9\n- Buttons: 7.2",
          rootPath: "/demo",
        }
      : { kind: "not-found" },
};
