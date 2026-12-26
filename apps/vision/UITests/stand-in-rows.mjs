import { calls } from "./stand-in-calls.mjs";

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

const answers = {
  news: `The dark theme is on every page now, and all the checks pass. I went through the pages one by one and compared the contrast before and after: links, chart labels and buttons are all above what the guidelines ask for.

The charts took the longest. Their labels were drawn with a fixed colour, so I moved them to the same tokens as the text, and they follow the theme from now on.

One thing is left for you: the icon in the header works in teal, blue and pink, and I'd like you to choose.`,
  page: `Here is how the contrast changed:\n\n\`\`\`inline-vis\n${page}\n\`\`\`\n\nThe whole report is in the thread's folder:\n\n::inline-vis{file=report.md source=thread-storage}`,
  compared: `Here is the home page in both themes:

![Light](/demo/pictures/home-light.png)
![Dark](/demo/pictures/home-dark.png)

The labels are easy to read in both.`,
  links: `The theme is ready to be merged:

https://github.com/example/shop/pull/214

I followed [the guide on contrast](https://example.com/guides/contrast) and took the colours from [this palette](https://example.org/palette). The old notes are at https://example.net/notes.`,
};

const letters = [
  [
    "thr_child_0",
    "The invoices are moved. All 214 of them have the same totals as before.",
  ],
  [
    "thr_child_1",
    "The tax rates are right for all countries but one. Should I ask support?",
  ],
  ["thr_live_4", "The dashboard loads in 0.8 s now, down from 4.1 s."],
];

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

const sent = {
  role: "user",
  text: "This is how it looks on my phone.",
  mentions: [],
  initiator: "user",
  senderThreadId: null,
  systemMessageKind: "unlabeled",
  systemMessageSubject: null,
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
  turnRequest: { isGrouped: false, kind: "message", status: "accepted" },
};

function rowsOf(name) {
  if (name === "mail") return letters.map(letter);
  if (name === "sent") return [sent];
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
