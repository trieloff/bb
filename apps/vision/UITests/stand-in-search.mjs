const DAY = 24 * 60 * 60_000;

const CHORES = [
  "Sort the paint colors",
  "Dark theme for mail",
  "Compare the shipping prices",
  "Shrink the header pictures",
  "Explain the refund rules",
  "Count the unused icons",
  "Larger type in the reader",
  "Check the opening hours",
];

export const oldThreads = Array.from({ length: 240 }, (_, index) => ({
  id: `thr_old_${index}`,
  title:
    index < CHORES.length
      ? CHORES[index]
      : `${CHORES[index % CHORES.length]}, part ${Math.floor(index / CHORES.length) + 1}`,
  isInShop: index % 3 === 0,
  archivedAgo: DAY * 1.5 + index * DAY * 0.4,
}));

const messages = [
  {
    thread: "thr_demo00000001",
    sourceKind: "user_message",
    text: "Add a dark mode toggle to the settings screen.",
    sourceSeq: 1,
  },
  {
    thread: "thr_shop_1",
    sourceKind: "user_message",
    text: "On a dark background the product photos need a light edge, or nobody sees where they end.",
    sourceSeq: 12,
  },
  {
    thread: "thr_old_1",
    sourceKind: "assistant_message",
    text: "…logos get a light edge in the dark theme, and links are a little brighter.",
    sourceSeq: 30,
  },
  {
    thread: "thr_old_6",
    sourceKind: "assistant_message",
    text: "White on dark needs a bit more weight.",
    sourceSeq: 8,
  },
];

const work = [
  {
    kind: "pull",
    repo: "example/demo",
    number: 233,
    title: "Dark theme",
    state: "draft",
    checks: "pending",
    threadId: "thr_demo00000001",
    age: 0.02,
  },
  {
    kind: "pull",
    repo: "example/shop",
    number: 142,
    title: "Mail in the dark theme",
    state: "merged",
    checks: "passing",
    threadId: null,
    age: 1.2,
  },
  {
    kind: "issue",
    repo: "example/shop",
    number: 97,
    title: "Logo is hard to see in dark mode",
    state: "open",
    checks: null,
    threadId: null,
    age: 3,
  },
  {
    kind: "pull",
    repo: "example/shop",
    number: 146,
    title: "Cart on one page",
    state: "open",
    checks: "passing",
    threadId: null,
    age: 0.1,
  },
  {
    kind: "pull",
    repo: "example/shop",
    number: 144,
    title: "Coupons stay in the cart",
    state: "open",
    inMergeQueue: true,
    checks: "pending",
    threadId: null,
    age: 0.2,
  },
  {
    kind: "pull",
    repo: "example/shop",
    number: 131,
    title: "Cart in three columns",
    state: "closed",
    checks: "failing",
    threadId: null,
    age: 9,
  },
  {
    kind: "issue",
    repo: "example/shop",
    number: 88,
    title: "Cart shows an old price",
    state: "closed",
    reason: "completed",
    checks: null,
    threadId: null,
    age: 6,
  },
  {
    kind: "issue",
    repo: "example/shop",
    number: 71,
    title: "Cart for two people",
    state: "closed",
    reason: "not_planned",
    checks: null,
    threadId: null,
    age: 20,
  },
];

const PROJECT_REPOS = {
  proj_demo00000001: "example/demo",
  proj_demo00000002: "example/shop",
};

export function listIssues({ projectId }) {
  const repo = PROJECT_REPOS[projectId] ?? null;
  return {
    repo,
    isUpstream: false,
    failure: null,
    results: work
      .filter(
        (one) =>
          one.kind === "issue" && one.state === "open" && one.repo === repo,
      )
      .map(({ age, ...one }) => ({
        ...one,
        url: `https://github.com/${one.repo}/issues/${one.number}`,
        updatedAt: Date.now() - age * DAY,
      })),
  };
}

const files = {
  proj_demo00000001: [
    "src/theme/dark.css",
    "src/theme/light.css",
    "src/search/index.ts",
    "README.md",
  ],
  proj_demo00000002: ["themes/dark/colors.json", "src/cart/coupons.ts"],
};

const wordsOf = (query) => query.toLowerCase().split(/\s+/).filter(Boolean);
const has = (text, words) =>
  words.every((word) => text.toLowerCase().includes(word));

function rangesIn(text, words) {
  const ranges = [];
  for (const word of words) {
    let start = text.toLowerCase().indexOf(word);
    while (start >= 0) {
      ranges.push({ start, end: start + word.length });
      start = text.toLowerCase().indexOf(word, start + word.length);
    }
  }
  return ranges.sort((a, b) => a.start - b.start);
}

export function searchThreads(threads, params) {
  const words = wordsOf(params.get("query") ?? "");
  const limit = Number(params.get("limitPerGroup") ?? 20);
  const rows = threads.flatMap((thread) => {
    const matches = [];
    if (has(thread.title, words))
      matches.push({
        sourceKind: "title",
        text: thread.title,
        highlightRanges: rangesIn(thread.title, words),
        sourceSeq: null,
      });
    const message = messages.find(
      (one) => one.thread === thread.id && has(one.text, words),
    );
    if (message)
      matches.push({
        sourceKind: message.sourceKind,
        text: message.text,
        highlightRanges: rangesIn(message.text, words),
        sourceSeq: message.sourceSeq,
      });
    return matches.length > 0 ? [{ thread, matches }] : [];
  });
  const group = (isArchived) => {
    const own = rows.filter(
      ({ thread }) => (thread.archivedAt !== null) === isArchived,
    );
    return {
      total: own.length,
      totalCapped: false,
      results: own.slice(0, limit),
    };
  };
  return { active: group(false), archived: group(true) };
}

export function searchPaths(projectId, params) {
  const words = wordsOf(params.get("query") ?? "");
  const paths = (files[projectId] ?? [])
    .filter((path) => has(path, words))
    .map((path) => ({
      kind: "file",
      path,
      name: path.split("/").at(-1),
      score: 1000 - path.length,
      positions: rangesIn(path, words).flatMap(({ start, end }) =>
        Array.from({ length: end - start }, (_, index) => start + index),
      ),
      folderPath: null,
    }));
  return { paths, truncated: false };
}

const SLOW = 4_000;
let hasBeenSlow = false;

export const restoreSearch = () => (hasBeenSlow = false);

export async function searchWork({ query, limit = 10 }) {
  const words = wordsOf(query);
  const isLate = words.includes("theme") && !hasBeenSlow;
  if (isLate) await new Promise((resolve) => setTimeout(resolve, SLOW));
  if (isLate) hasBeenSlow = true;
  const results = work
    .slice(0, isLate ? 1 : undefined)
    .filter(({ title, number }) => has(`${title} #${number}`, words))
    .map(({ age, ...item }) => ({
      ...item,
      url: `https://github.com/${item.repo}/${item.kind === "pull" ? "pull" : "issues"}/${item.number}`,
      updatedAt: Date.now() - age * DAY,
    }));
  return {
    results: results.slice(0, limit),
    capped: results.length > limit,
    failure: isLate
      ? "Not all repositories were searched. GitHub didn't answer in time."
      : null,
  };
}
