import { encoded } from "./stand-in-pictures.mjs";

const DAY = 86_400_000;

const skies = {
  a1: [600, 450, [250, 176, 120], [120, 60, 90], [60, 30, 70]],
  a2: [450, 600, [160, 205, 235], [60, 120, 110], [25, 65, 70]],
  a3: [600, 400, [245, 220, 170], [190, 120, 70], [90, 50, 40]],
  a4: [400, 400, [110, 90, 160], [60, 40, 110], [25, 20, 60]],
  a5: [600, 340, [200, 230, 210], [90, 150, 90], [35, 80, 50]],
  a6: [500, 500, [235, 150, 150], [150, 60, 80], [70, 25, 50]],
  b1: [600, 450, [150, 200, 240], [50, 110, 170], [20, 50, 100]],
  c1: [600, 450, [245, 205, 120], [190, 110, 40], [100, 50, 20]],
  c2: [450, 600, [240, 235, 215], [150, 130, 100], [80, 65, 50]],
};

export function landscape([width, height, sky, far, near]) {
  const stride = width * 3 + 1;
  const pixels = Buffer.alloc(stride * height);
  const sun = [width * 0.68, height * 0.34, Math.min(width, height) * 0.09];
  for (let x = 0; x < width; x += 1) {
    const at = x / width;
    const ridge = height * (0.56 + 0.1 * Math.sin(at * 7 + sky[0]));
    const slope = height * (0.76 + 0.07 * Math.sin(at * 11 + far[0]));
    for (let y = 0; y < height; y += 1) {
      const isSun = Math.hypot(x - sun[0], y - sun[1]) < sun[2];
      const fade = 0.7 + (0.3 * y) / height;
      const colour = y > slope ? near : y > ridge ? far : sky;
      const light = y > ridge ? 1 : fade;
      for (let part = 0; part < 3; part += 1)
        pixels[y * stride + 1 + x * 3 + part] =
          isSun && y < ridge ? 250 : Math.round(colour[part] * light);
    }
  }
  return encoded(width, height, pixels);
}

const drawn = new Map();

export function coverPicture(hash) {
  if (!drawn.has(hash)) drawn.set(hash, landscape(skies[hash] ?? skies.a1));
  return drawn.get(hash);
}

const picture = (hash) => ({
  hash,
  width: skies[hash][0],
  height: skies[hash][1],
  from: "shown",
});

const turns = {
  from: Date.now() - 9 * DAY,
  step: DAY,
  counts: [2, 0, 5, 9, 3, 0, 1, 6, 12, 4],
};

const known = [
  {
    threadId: "thr_demo00000001",
    hue: 52,
    hueFrom: "picture",
    pictures: ["a1", "a2", "a3", "a4", "a5", "a6"].map(picture),
    total: 14,
  },
  {
    threadId: "thr_demo00000002",
    hue: 243,
    hueFrom: "picture",
    pictures: ["b1"].map(picture),
    total: 1,
  },
  {
    threadId: "thr_demo00000003",
    hue: 164,
    hueFrom: "name",
    pictures: [],
    total: 0,
    languages: [
      { name: "swift", share: 0.6 },
      { name: "typescript", share: 0.3 },
      { name: "shell", share: 0.1 },
    ],
  },
  {
    threadId: "thr_coordinator_0",
    hue: 72,
    hueFrom: "picture",
    pictures: ["c1", "c2"].map(picture),
    total: 2,
  },
  {
    threadId: "thr_coord_lantern",
    hue: 150,
    hueFrom: "picture",
    pictures: ["a5"].map(picture),
    total: 1,
  },
  {
    threadId: "thr_coord_hazel",
    hue: 62,
    hueFrom: "picture",
    pictures: ["a3", "c2"].map(picture),
    total: 2,
  },
  {
    threadId: "thr_fix_the_login_redirect",
    hue: 62,
    hueFrom: "picture",
    pictures: ["c1"].map(picture),
    total: 1,
  },
  {
    threadId: "thr_retry_a_payment_that_failed",
    hue: 243,
    hueFrom: "picture",
    pictures: ["b1"].map(picture),
    total: 1,
  },
  {
    threadId: "thr_search_index_second_pass",
    hue: 150,
    hueFrom: "picture",
    pictures: ["a5"].map(picture),
    total: 1,
  },
  {
    threadId: "thr_release_3_2",
    hue: 300,
    hueFrom: "picture",
    pictures: ["a4"].map(picture),
    total: 1,
  },
].map((cover) => ({ ...cover, turns }));

const chosen = new Map();

export const restoreCovers = () => chosen.clear();

function coverOf(cover) {
  const { picture: first, hue } = chosen.get(cover.threadId) ?? {};
  const pictures = first
    ? [
        { ...picture(first), from: "hand" },
        ...cover.pictures.filter(({ hash }) => hash !== first),
      ]
    : cover.pictures;
  return hue == null
    ? { ...cover, pictures }
    : { ...cover, pictures, hue, hueFrom: "hand" };
}

const sinceRead = (threadId) => {
  const seed = [...threadId].reduce(
    (sum, letter) => (sum * 31 + letter.charCodeAt()) % 997,
    7,
  );
  const bars = Array.from({ length: 60 }, (_, place) =>
    place % (2 + (seed % 9)) === 0 ? 1 + ((place * seed) % 5) : 0,
  );
  return {
    threadId,
    since: Date.now() - 3_600_000,
    calls: bars.reduce((sum, count) => sum + count, 0),
    bars,
    work: seed % 4 && {
      commits: seed % 3,
      added: seed * 3,
      removed: seed % 50,
    },
  };
};

export const coverAnswers = {
  listSinceRead: ({ threadIds }) => ({
    now: Date.now(),
    threads: threadIds
      .map(sinceRead)
      .map((one) => ({ ...one, work: one.work || null })),
  }),
  listCovers: ({ threadIds }) => ({
    picturePath: "plugins/decisions/http/cover-picture",
    covers: known
      .filter(({ threadId }) => threadIds?.includes(threadId) ?? true)
      .map(coverOf),
  }),
  setCover({ threadId, ...choice }) {
    const cover = known.find((one) => one.threadId === threadId);
    if (!cover) return { ok: false, reason: "There's no such thread." };
    chosen.set(threadId, { ...chosen.get(threadId), ...choice });
    return { ok: true, cover: coverOf(cover) };
  },
};
