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

const pages = [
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

const documents = {
  "example.org/palette": document(
    "A palette of twelve calm colours",
    `<header>Calm Colours</header><main><h1>Twelve calm colours</h1><div>${colours
      .map((colour) => `<i style="background: ${colour}"></i>`)
      .join("")}</div></main>`,
  ),
  "example.net/measurements": document(
    "Contrast, measured",
    "<header>Measurements</header><main><h1>Contrast, measured</h1><p>All 38 pages in both themes.</p></main>",
  ),
};

export function pageAt(address) {
  return documents[address] ?? null;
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
  prState: () => ({ state: "open", threads: [], pending: [] }),
  prAction: (asked) => {
    hear(asked);
    return { delivery: "sent" };
  },
};
