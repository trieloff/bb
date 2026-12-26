import { hear } from "./stand-in-pending.mjs";

const image = (path) =>
  `/api/v1/plugins/unfurl/http/img?u=${encodeURIComponent(path)}&s=demo`;

const page = (url, about) => ({
  url,
  domain: new URL(url).host,
  siteName: null,
  author: null,
  kind: "website",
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

export const linkAnswers = {
  config: () => ({
    standalone: true,
    prActions: true,
    singleLinkCard: true,
    hover: true,
    touchCards: true,
    maxStandalone: 3,
    maxCompact: 4,
    skip: [],
    claimed: [],
    claimedBy: [],
  }),
  unfurl: ({ url }) => {
    const preview = pages.find((known) => known.url === url);
    return preview ? { ok: true, preview } : { ok: false, reason: "not-found" };
  },
  prState: () => ({ state: "open", threads: [], pending: [] }),
  prAction: (asked) => {
    hear(asked);
    return { delivery: "sent" };
  },
};
