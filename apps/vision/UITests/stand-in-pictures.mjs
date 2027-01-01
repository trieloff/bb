import { crc32, deflateSync } from "node:zlib";
import { box, lamp } from "./stand-in-models.mjs";

const colours = {
  light: { page: 0xf4f5f7, card: 0xffffff, text: 0x30343c, main: 0x4b4edb },
  dark: { page: 0x15171c, card: 0x23262e, text: 0xd5d8df, main: 0x9a9cf5 },
};

function shapes(width, height, { card, text, main }) {
  const unit = Math.min(width, height) / 24;
  const inner = width - 4 * unit;
  const across = width > height ? 3 : 1;
  const side = (inner - (across - 1) * unit) / across;
  const cards = Array.from({ length: 12 }, (_, index) => {
    const left = 2 * unit + (index % across) * (side + unit);
    const top = 7 * unit + Math.floor(index / across) * 7 * unit;
    return [
      [left, top, side, 6 * unit, card],
      [left + unit, top + unit, side * 0.5, unit * 0.8, text],
      [
        left + unit,
        top + 3 * unit,
        side * (0.3 + (index % 4) / 10),
        unit,
        main,
      ],
    ];
  });
  return [
    [0, 0, width, 4 * unit, card],
    [2 * unit, 1.5 * unit, 5 * unit, unit, main],
    [width - 6 * unit, 1.5 * unit, 4 * unit, unit, text],
    ...cards.flat(),
  ];
}

export function chunk(type, data) {
  const body = Buffer.concat([Buffer.from(type), data]);
  const size = Buffer.alloc(4);
  size.writeUInt32BE(data.length);
  const sum = Buffer.alloc(4);
  sum.writeUInt32BE(crc32(body));
  return Buffer.concat([size, body, sum]);
}

function page(width, height, look) {
  const stride = width * 3 + 1;
  const pixels = Buffer.alloc(stride * height);
  const ground = [0, 0, width, height, colours[look].page];
  for (const [left, top, wide, high, colour] of [
    ground,
    ...shapes(width, height, colours[look]),
  ]) {
    const from = Math.round(left);
    const to = Math.min(width, Math.round(left + wide));
    const row = Buffer.alloc((to - from) * 3);
    for (let at = 0; at < row.length; at += 3) row.writeUIntBE(colour, at, 3);
    const end = Math.min(height, Math.round(top + high));
    for (let y = Math.round(top); y < end; y += 1)
      row.copy(pixels, y * stride + 1 + from * 3);
  }
  return encoded(width, height, pixels);
}

export function encoded(width, height, pixels) {
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header.set([8, 2, 0, 0, 0], 8);
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk("IHDR", header),
    chunk("IDAT", deflateSync(pixels)),
    chunk("IEND", Buffer.alloc(0)),
  ]);
}

const drawing = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 300" width="400" height="300">
  <rect width="400" height="300" fill="#fff"/>
  <rect x="40" y="40" width="320" height="220" rx="24" fill="none" stroke="#4b4edb" stroke-width="8"/>
  <circle cx="200" cy="150" r="56" fill="#0f766e"/>
</svg>`;

const icon = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96" width="96" height="96">
  <rect width="96" height="96" fill="#4b4edb"/>
  <path d="M28 36h40l-5 34H33z M38 36a10 10 0 0 1 20 0" fill="none" stroke="#fff" stroke-width="6"/>
</svg>`;

const pictures = {
  "/demo/pictures/icon.svg": () => Buffer.from(icon),
  "/demo/pictures/sketch.svg": () => Buffer.from(drawing),
  "/demo/pictures/home-light.png": () => page(1200, 760, "light"),
  "/demo/pictures/home-dark.png": () => page(1200, 760, "dark"),
  "/demo/pictures/phone-light.png": () => page(590, 1280, "light"),
  "/demo/pictures/phone-dark.png": () => page(590, 1280, "dark"),
  "/demo/pictures/lamp.glb": lamp,
  "/demo/pictures/crate.glb": () => box(page(1200, 760, "light")),
};

const SIZES = { home: [1200, 760], phone: [590, 1280] };

export const contextImage = (name) => {
  const [width, height] = SIZES[name.split("-")[0]] ?? [1600, 1000];
  return { image: `/demo/pictures/${name}.png`, size: { width, height } };
};

export const sketch = { image: "/demo/pictures/sketch.svg", size: null };

export const pictureAt = (path) => pictures[path]?.() ?? null;
