import { hear } from "./stand-in-pending.mjs";

const image = (path) =>
  `/api/v1/plugins/unfurl/http/img?u=${encodeURIComponent(path)}&s=demo`;

const page = (url, about) => ({
  url,
  domain: new URL(url).host,
  siteName: null,
  author: null,
  kind: "page",
  image: null,
  largeImage: false,
  favicon: null,
  themeColor: null,
  publishedAt: null,
  fileSize: null,
  mediaType: null,
  detail: null,
  ...about,
});

const github = (path, type, about, facts) =>
  page(`https://github.com/example/${path}`, {
    domain: "github.com",
    siteName: "GitHub",
    kind: type === "repository" ? "repository" : "github",
    refreshAfter: 60,
    publishedAt: "2026-05-04T09:30:00.000Z",
    avatar: about.author ? image("/demo/pictures/home-dark.png") : null,
    ...about,
    github: {
      type,
      repo: `example/${path.split("/")[0]}`,
      number: null,
      state: null,
      checks: null,
      labels: [],
      ...facts,
    },
  });

const post = (path, words, about) =>
  page(`https://x.com/${path}`, {
    domain: "x.com",
    siteName: "X",
    kind: "tweet",
    title: `${words.name} (${words.handle})`,
    description: words.text.replaceAll("\n", " "),
    author: words.name,
    publishedAt: "2026-05-04T09:30:00.000Z",
    ...about,
    post: { media: null, quote: null, ...words },
  });

const kinds = [
  post("mira_example/status/1001", {
    name: "Mira Example",
    handle: "@mira_example",
    text: "Dark mode is done.\n\nThe hard part wasn’t the colours. It was the 38 places that had their own idea of grey.",
    quote: {
      name: "Jon Sample",
      handle: "@jon_sample",
      text: "How long can it take to turn a page dark?",
    },
  }),
  post("jon_sample/status/1002", {
    name: "Jon Sample",
    handle: "@jon_sample",
    text: "The new settings, side by side.",
    media: "photo",
  }),
  post("jon_sample/status/1003", {
    name: "Jon Sample",
    handle: "@jon_sample",
    text: "And the old ones, for comparison.",
    media: "photo",
  }),
  github(
    "shop/pull/215",
    "pull",
    {
      title: "Keep coupons when a guest signs in",
      description:
        "Coupons of the guest’s basket are added to the ones that are already there.",
      author: "mira-example",
    },
    {
      number: 215,
      state: "draft",
      checks: "pending",
      additions: 128,
      deletions: 34,
      files: 6,
      comments: 3,
      labels: [{ name: "checkout", color: "1f6f78" }],
    },
  ),
  github(
    "shop/issues/198",
    "issue",
    {
      title: "Coupon is gone after signing in",
      description:
        "Add a coupon as a guest, then sign in. The basket is still there, but the coupon isn’t.",
      author: "jon-sample",
    },
    {
      number: 198,
      state: "open",
      comments: 5,
      labels: [
        { name: "bug", color: "d73a4a" },
        { name: "checkout", color: "1f6f78" },
      ],
    },
  ),
  github(
    "shop/issues/198#issuecomment-77",
    "comment",
    {
      title: "Coupon is gone after signing in",
      description:
        "I can see it on staging too. It only happens if the account had a basket before.",
      author: "mira-example",
    },
    { number: 198, state: "open" },
  ),
  github(
    "shop/actions/runs/9001",
    "run",
    {
      title: "Keep coupons when a guest signs in",
      description: "Failed at “Run the checkout tests”",
    },
    {
      state: "failure",
      ref: "keep-coupons",
      workflow: "Tests",
      seconds: 272,
    },
  ),
  github(
    "shop/blob/main/src/basket.ts#L41-L46",
    "file",
    {
      title: "src/basket.ts",
      code: {
        path: "src/basket.ts",
        from: 41,
        lines: [
          "export function merge(ours: Basket, theirs: Basket) {",
          "  const items = [...theirs.items, ...ours.items];",
          "  // A coupon counts once.",
          "  const coupons = unique([...theirs.coupons, ...ours.coupons]);",
          "  return { ...ours, items, coupons };",
          "}",
        ],
      },
    },
    { ref: "main" },
  ),
  github(
    "shop/commit/4f2a91c",
    "commit",
    {
      title: "Count a coupon only once",
      description: "Two baskets may have the same one.",
      author: "mira-example",
    },
    { ref: "4f2a91c", checks: "success", additions: 12, deletions: 3 },
  ),
  github(
    "shop/releases/tag/v2.4.0",
    "release",
    {
      title: "Version 2.4",
      description:
        "A dark theme, coupons that stay, and a basket that opens twice as fast.",
      author: "jon-sample",
    },
    { ref: "v2.4.0" },
  ),
  github(
    "shop",
    "repository",
    {
      title: "example/shop",
      description: "A small shop to try things out with.",
      detail: "TypeScript",
    },
    { stars: 1240 },
  ),
  page("https://developer.apple.com/documentation/swiftui/view/task", {
    title: "task(_:)",
    description: "Adds work to do before this view appears.",
    siteName: "Apple Developer",
    detail: "SwiftUI · Instance Method",
    kind: "reference",
    code: {
      path: "declaration.swift",
      from: null,
      lines: [
        "func task(",
        "  _ action: @escaping () async -> Void",
        ") -> some View",
      ],
    },
  }),
  page("https://example.com/account/orders", {
    title: "Your orders",
    description: "What you bought, and where it is.",
    favicon: image("/demo/pictures/icon.svg"),
  }),
];

const standings = [
  [216, "pull", "open", "Keep the cart for a week", { inMergeQueue: true }],
  [217, "pull", "open", "Say what a coupon is worth"],
  [212, "pull", "merged", "Round prices the same way everywhere"],
  [209, "pull", "closed", "Cart in three columns"],
  [197, "issue", "completed", "Prices jump while the cart loads"],
  [186, "issue", "not-planned", "Cart for two people"],
].map(([number, type, state, title, more]) =>
  github(
    `shop/${type === "pull" ? "pull" : "issues"}/${number}`,
    type,
    { title, author: "mira-example" },
    {
      number,
      state,
      checks: type === "pull" ? "success" : null,
      comments: 2,
      ...more,
    },
  ),
);

const pages = [
  ...kinds,
  ...standings,
  page("https://github.com/example/shop/pull/214", {
    title: "Add a dark theme to the settings by example · Pull Request #214",
    description:
      "Every page follows the theme now, charts included. Links, labels and buttons keep the contrast the guidelines ask for.",
    siteName: "GitHub",
    image: { src: image("/demo/pictures/home-dark.png"), alt: null },
    largeImage: true,
  }),
  page("https://example.com/guides/contrast", {
    title: "Contrast that works in the dark",
    description: "How to choose colours that stay readable in both themes.",
    siteName: "Example Guides",
    detail: "6 min read",
    image: { src: image("/demo/pictures/home-light.png"), alt: "A page" },
    largeImage: true,
  }),
  page("https://example.org/palette", {
    title: "A palette of twelve calm colours",
    description:
      "Teal, blue and ten others, each with a lighter and a darker tone.",
  }),
];

const reasons = { "https://example.net/measurements": "no-metadata" };

const document = (title, body) => `<!doctype html><html lang="en"><head>
  <meta charset="utf-8"><meta name="viewport" content="width=device-width">
  <title>${title}</title><style>
    :root { color-scheme: light dark }
    body { margin: 0; font: 26px/1.4 system-ui }
    header { padding: 28px 48px; background: #1f6f78; color: white; font-weight: 600 }
    main { padding: 24px 48px } h1 { margin: 0 0 20px; font-size: 52px }
    div { display: flex; gap: 12px } i { flex: 1; height: 120px; border-radius: 12px }
  </style></head><body>${body}</body></html>`;

const colours = [
  "#1f6f78",
  "#2d7dd2",
  "#7b5ea7",
  "#c8553d",
  "#e0a030",
  "#4f9d69",
];

const bars = Array.from(
  { length: 8 },
  () => '<p style="height: 26px; background: #8883; border-radius: 8px"></p>',
).join("");

const drawn = (width, height, ground, inside) =>
  `data:image/svg+xml,${encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}"><rect width="100%" height="100%" fill="${ground}"/>${inside}</svg>`,
  )}`;

const photo = drawn(
  1028,
  580,
  "#15171c",
  colours
    .map(
      (colour, index) =>
        `<rect x="${80 + index * 150}" y="${380 - index * 50}" width="110" height="${120 + index * 50}" rx="10" fill="${colour}"/>`,
    )
    .join(""),
);
const portrait = drawn(
  96,
  96,
  "#2d7dd2",
  '<circle cx="48" cy="38" r="17" fill="white"/><circle cx="48" cy="92" r="32" fill="white"/>',
);

const documents = {
  "platform.twitter.com/embed/Tweet.html?id=1002": document(
    "Post",
    `<article style="padding: 12px 17px"><b data-testid="UserAvatar-Container-jon"><img src="${portrait}" width="48" height="48"></b><p data-testid="tweetText">The new settings, side by side.</p><img src="${photo}" width="514" height="290"></article>`,
  ),
  "example.com/account/orders": document(
    "Sign in",
    '<header>Example</header><main><h1>Sign in to see your orders</h1><input type="email"> <input type="password"></main>',
  ),
  "example.com/loading": document(
    "News",
    `<header>News</header><main>${bars}</main>`,
  ),
  "example.org/palette": document(
    "A palette of twelve calm colours",
    `<header>Calm Colours</header><main><h1>Twelve calm colours</h1><p>Each with a lighter and a darker tone.</p><div>${colours
      .map((colour) => `<i style="background: ${colour}"></i>`)
      .join("")}</div></main>`,
  ),
  "example.net/measurements": document(
    "Contrast, measured",
    "<header>Measurements</header><main><h1>Contrast, measured</h1><p>All 38 pages in both themes.</p></main>" +
      '<aside style="position: fixed; inset: auto 0 0; padding: 40px; background: #888">We use cookies <button>Accept</button></aside>',
  ),
};

export function pageAt(address) {
  const { host, pathname, searchParams } = new URL(`https://${address}`);
  const id = searchParams.get("id");
  return documents[`${host}${pathname}${id ? `?id=${id}` : ""}`] ?? null;
}

export const linkAnswers = {
  config: () => ({
    standalone: true,
    prActions: true,
    singleLinkCard: true,
    hover: true,
    touchCards: true,
    maxStandalone: 1,
    maxCompact: 1,
    skip: [],
    claimed: [],
    claimedBy: [],
  }),
  unfurl: ({ url }) => {
    const preview = pages.find((known) => known.url === url);
    return preview
      ? { ok: true, preview }
      : { ok: false, reason: reasons[url] ?? "http-404" };
  },
  prState: ({ url }) => {
    const facts = standings.find((known) => known.url === url)?.github;
    return {
      state: facts?.state ?? "open",
      inMergeQueue: facts?.inMergeQueue ?? false,
      threads: [],
      pending: [],
    };
  },
  prAction: (asked) => {
    hear(asked);
    return { delivery: "sent" };
  },
};
