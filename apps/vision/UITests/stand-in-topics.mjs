const demo = "proj_demo00000001";
const shop = "proj_demo00000002";
const old = (...places) => places.map((place) => `thr_old_${place}`);

const topics = [
  {
    name: "Dark theme",
    threadIds: ["thr_demo00000001", ...old(1, 9, 17, 25, 33, 201)],
    projectIds: [demo, shop],
    days: [0, 0, 1, 0, 0, 0, 0, 0, 1, 2, 5, 4, 4, 3],
  },
  {
    name: "Shipping prices",
    threadIds: old(2, 10, 18, 26, 34),
    projectIds: [demo, shop],
    days: [0, 0, 0, 1, 1, 0, 1, 3, 2, 2, 2, 3, 3, 3],
  },
  {
    name: "Coupons in the cart",
    threadIds: ["thr_shop_0", "thr_shop_2", ...old(3, 6)],
    projectIds: [shop],
    days: [0, 0, 0, 1, 1, 0, 0, 2, 3, 0, 0, 0, 0, 1],
  },
  {
    name: "Header pictures",
    threadIds: old(3, 11, 19, 27, 35, 43),
    projectIds: [demo, shop],
    days: [0, 0, 0, 1, 0, 1, 2, 3, 0, 5, 4, 4, 5, 4],
  },
  {
    name: "Refund rules",
    threadIds: old(4, 12, 20, 28),
    projectIds: [demo, shop],
    days: [0, 0, 0, 0, 0, 0, 0, 1, 4, 5, 2, 3, 2, 2],
  },
  {
    name: "Opening hours",
    threadIds: old(7, 15, 23, 31, 39),
    projectIds: [demo, shop],
    days: [0, 0, 0, 0, 1, 0, 5, 5, 4, 3, 2, 1, 1, 0],
  },
].map((topic, index) => ({
  id: `topic_${index}`,
  phrase: topic.name.toLowerCase(),
  threadsThisWeek: Math.min(
    topic.threadIds.length,
    topic.days.slice(7).reduce((sum, count) => sum + count, 0),
  ),
  ...topic,
}));

const phrases = [
  ["dark theme for mail", 30],
  ["dark mode", 3],
  ["dark background", 2],
  ["shipping prices", 30],
  ["header pictures", 30],
  ["release notes", 2],
  ["refund rules", 30],
];

const begins = (text, letters) =>
  ` ${text.toLowerCase()}`.includes(` ${letters}`);

export const topicAnswers = {
  listTopics: ({ limit = 8 }) => ({
    topics: topics.slice(0, limit),
    foundAt: Date.now(),
  }),
  listWords: () => ({ words: ["kite", "cmake"], foundAt: Date.now() }),
  suggestSearch({ query = "", limit = 6 }) {
    const letters = query.trim().toLowerCase();
    if (!letters) return { suggestions: [] };
    const found = [
      ...topics
        .filter(({ name }) => begins(name, letters))
        .slice(0, 2)
        .map((topic) => ({
          text: topic.name,
          threads: topic.threadIds.length,
          topic,
        })),
      ...phrases
        .filter(([text]) => begins(text, letters))
        .map(([text, threads]) => ({ text, threads, topic: null })),
    ];
    return { suggestions: found.slice(0, limit) };
  },
};
