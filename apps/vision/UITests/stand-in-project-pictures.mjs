import { landscape } from "./stand-in-covers.mjs";
import { projectID } from "./stand-in-crowd.mjs";
import { encoded } from "./stand-in-pictures.mjs";

const WHITE = [255, 255, 255];
const BLACK = [20, 20, 22];

const ring = (x, y) => Math.abs(Math.hypot(x, y) - 0.52) - 0.16;
const kite = (x, y) => Math.abs(x) + Math.abs(y) * 0.75 - 0.6;
const drop = (x, y) => Math.hypot(x, Math.max(y, y * 0.55) - 0.12) - 0.5;
const bars = (x, y) =>
  Math.max(Math.abs(((x + 1.2) % 0.48) - 0.24) - 0.13, Math.abs(y) - 0.55);

function icon(shape, ink, ground) {
  const side = 200;
  const stride = side * 3 + 1;
  const pixels = Buffer.alloc(stride * side);
  for (let row = 0; row < side; row += 1)
    for (let column = 0; column < side; column += 1) {
      const far = shape((column * 2) / side - 1, (row * 2) / side - 1);
      const share = Math.min(1, Math.max(0, 0.5 - (far * side) / 2));
      for (let part = 0; part < 3; part += 1)
        pixels[row * stride + 1 + column * 3 + part] = Math.round(
          ink[part] * share + ground[part] * (1 - share),
        );
    }
  return encoded(side, side, pixels);
}

const sky = (...colours) => landscape([360, 180, ...colours]);
const drawings = {
  e1: () => sky([246, 214, 150], [120, 160, 90], [60, 100, 60]),
  e2: () => sky([150, 200, 235], [60, 110, 160], [25, 50, 95]),
  e3: () => sky([235, 160, 150], [150, 70, 90], [70, 30, 55]),
  e4: () => sky([90, 80, 140], [55, 45, 100], [25, 22, 60]),
  e5: () => sky([205, 230, 215], [95, 150, 120], [40, 85, 75]),
  f1: () => icon(ring, BLACK, WHITE),
  f2: () => icon(kite, [214, 92, 60], WHITE),
  f3: () => icon(drop, WHITE, [44, 98, 150]),
  f4: () => icon(bars, BLACK, WHITE),
};

const drawn = new Map();

export function projectPicture(hash) {
  if (!drawings[hash]) return null;
  if (!drawn.has(hash)) drawn.set(hash, drawings[hash]());
  return drawn.get(hash);
}

const pictures = {
  proj_demo00000001: "f1",
  proj_garden: "e1",
};
const inCrowd = {
  "Web shop": "e2",
  Payments: "f4",
  Editor: "f1",
  Manual: "e5",
  Uploads: "e4",
  "Mobile app": "e3",
  Servers: "f3",
  Translations: "f3",
  Mail: "f2",
  Reports: "f2",
};
const owners = ["f1", null, "f2", "f3"];
const TOOLS =
  "Alder Aspen Basil Bramble Clover Coral Ember Finch Flint Garnet Heron Iris Ivy Juniper Larch Lichen".split(
    " ",
  );

for (const [name, hash] of Object.entries(inCrowd))
  pictures[projectID(name)] = hash;
for (const [index, name] of TOOLS.entries())
  if (owners[index % 4])
    pictures[projectID(`${name} tools`)] = owners[index % 4];

export const projectPictureAnswers = {
  listProjectPictures: () => ({
    picturePath: "plugins/decisions/http/cover-picture",
    projects: Object.entries(pictures).map(([projectId, hash]) => ({
      projectId,
      hash,
      width: hash.startsWith("e") ? 360 : 200,
      height: hash.startsWith("e") ? 180 : 200,
      kind: hash.startsWith("e") ? "picture" : "icon",
    })),
  }),
};
