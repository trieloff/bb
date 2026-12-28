import { mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const SIGNS = {
  "github.pull": "git-pull-request",
  "github.pull.draft": "git-pull-request-draft",
  "github.pull.queued": "git-merge-queue",
  "github.pull.merged": "git-merge",
  "github.pull.closed": "git-pull-request-closed",
  "github.issue": "issue-opened",
  "github.issue.completed": "issue-closed",
  "github.issue.unplanned": "skip",
};
const BOX = 16;
const UNIT = 79 / BOX;
const CAP_HEIGHT = 70.459;
const BASELINES = { S: 696, M: 1126, L: 1556 };
const MARGIN = 7;
const WEIGHTS = [
  { name: "Ultralight", growth: -0.4, center: 559.711 },
  { name: "Regular", growth: 0, center: 1449.84 },
  { name: "Black", growth: 0.4, center: 2933.4 },
];

const plus = (a, b, times = 1) => [a[0] + b[0] * times, a[1] + b[1] * times];
const minus = (a, b) => plus(a, b, -1);
const dot = (a, b) => a[0] * b[0] + a[1] * b[1];
const cross = (a, b) => a[0] * b[1] - a[1] * b[0];
const unit = (a) => [a[0] / Math.hypot(...a), a[1] / Math.hypot(...a)];
const near = (a, b) => Math.hypot(...minus(a, b)) < 1e-6;

function arc(from, radius, isLarge, isSweep, to) {
  const half = minus(from, to).map((side) => side / 2);
  const r = Math.max(radius, Math.hypot(...half));
  const reach = Math.sqrt(Math.max(0, (r * r) / dot(half, half) - 1));
  const side = isLarge === isSweep ? -1 : 1;
  const middle = [(from[0] + to[0]) / 2, (from[1] + to[1]) / 2];
  const center = plus(middle, [half[1], -half[0]], reach * side);
  const start = Math.atan2(from[1] - center[1], from[0] - center[0]);
  const end = Math.atan2(to[1] - center[1], to[0] - center[0]);
  const turn = 2 * Math.PI;
  const angle = isSweep
    ? (((end - start) % turn) + turn) % turn
    : -((((start - end) % turn) + turn) % turn);
  const count = Math.ceil(Math.abs(angle) / (Math.PI / 2) - 1e-3);
  const step = angle / count;
  const handle = (4 / 3) * Math.tan(step / 4) * r;
  const at = (turned) => plus(center, [Math.cos(turned), Math.sin(turned)], r);
  const along = (turned) => [-Math.sin(turned), Math.cos(turned)];
  return Array.from({ length: count }, (_, index) => {
    const [a, b] = [start + index * step, start + (index + 1) * step];
    const first = index === 0 ? from : at(a);
    const last = index === count - 1 ? to : at(b);
    return [
      first,
      plus(first, along(a), handle),
      plus(last, along(b), -handle),
      last,
    ];
  });
}

function line(from, to) {
  const third = minus(to, from).map((side) => side / 3);
  return [from, plus(from, third), minus(to, third), to];
}

function contours(path) {
  const found = [];
  let segments = [];
  let [at, start, control] = [[0, 0], [0, 0], null];
  const add = (...next) => {
    segments.push(...next.filter((segment) => !near(segment[0], segment[3])));
    at = next.at(-1)[3];
  };
  const close = () => {
    if (!near(at, start)) add(line(at, start));
    if (segments.length > 0) found.push(segments);
    segments = [];
    at = start;
  };
  for (const [, letter, rest] of path.matchAll(/([a-zA-Z])([^a-zA-Z]*)/gu)) {
    const kind = letter.toUpperCase();
    const isRelative = letter !== kind;
    let text = rest;
    const number = () => {
      const match = /^[\s,]*([-+]?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?)/u.exec(
        text,
      );
      text = text.slice(match[0].length);
      return Number(match[1]);
    };
    const flag = () => {
      const match = /^[\s,]*([01])/u.exec(text);
      text = text.slice(match[0].length);
      return match[1] === "1";
    };
    const point = () => {
      const read = [number(), number()];
      return isRelative ? plus(at, read) : read;
    };
    if (kind === "Z") {
      close();
      continue;
    }
    let isFirst = true;
    while (/\d/u.test(text)) {
      let smooth = null;
      if (kind === "M" && isFirst) {
        if (segments.length > 0) close();
        at = start = point();
      } else if (kind === "M" || kind === "L") {
        add(line(at, point()));
      } else if (kind === "H") {
        add(line(at, [number() + (isRelative ? at[0] : 0), at[1]]));
      } else if (kind === "V") {
        add(line(at, [at[0], number() + (isRelative ? at[1] : 0)]));
      } else if (kind === "C") {
        const [a, b, to] = [point(), point(), point()];
        smooth = b;
        add([at, a, b, to]);
      } else if (kind === "S") {
        const a = control === null ? at : plus(at, minus(at, control));
        const [b, to] = [point(), point()];
        smooth = b;
        add([at, a, b, to]);
      } else if (kind === "A") {
        const [radius, , , isLarge, isSweep] = [
          number(),
          number(),
          number(),
          flag(),
          flag(),
        ];
        add(...arc(at, radius, isLarge, isSweep, point()));
      } else {
        throw new Error(`No way to read ${letter}`);
      }
      control = smooth;
      isFirst = false;
    }
  }
  if (segments.length > 0) close();
  return found;
}

const outline = (segments) =>
  segments.flatMap(([a, b, c, d]) =>
    [0, 0.25, 0.5, 0.75].map((t) => {
      const s = 1 - t;
      return [0, 1].map(
        (axis) =>
          s ** 3 * a[axis] +
          3 * s * s * t * b[axis] +
          3 * s * t * t * c[axis] +
          t ** 3 * d[axis],
      );
    }),
  );

const area = (points) =>
  points.reduce(
    (sum, point, index) =>
      sum + cross(point, points[(index + 1) % points.length]),
    0,
  ) / 2;

const isInside = ([x, y], points) =>
  points.reduce((inside, [ax, ay], index) => {
    const [bx, by] = points[(index + 1) % points.length];
    const crosses =
      ay > y !== by > y && x < ((bx - ax) * (y - ay)) / (by - ay) + ax;
    return crosses ? !inside : inside;
  }, false);

function direction(segment, isEnd) {
  const points = isEnd ? [...segment].reverse() : segment;
  const other = points.slice(1).find((point) => !near(point, points[0]));
  const way = unit(minus(other, points[0]));
  return isEnd ? way.map((side) => -side) : way;
}

function grow(segments, distance) {
  if (distance === 0) return segments;
  const count = segments.length;
  const normal = ([x, y]) => [y, -x];
  const corners = segments.map((segment, index) => {
    const before = normal(
      direction(segments[(index + count - 1) % count], true),
    );
    const after = normal(direction(segment, false));
    const sum = plus(before, after);
    return plus(
      segment[0],
      sum,
      distance / Math.max(0.35, 1 + dot(before, after)),
    );
  });
  const isTurned = segments.map(
    (segment, index) =>
      dot(
        minus(corners[(index + 1) % count], corners[index]),
        minus(segment[3], segment[0]),
      ) <= 0,
  );
  const first = isTurned.indexOf(false);
  for (let step = 0; step < count; step += 1) {
    const from = (first + step) % count;
    if (!isTurned[from]) continue;
    let length = 1;
    while (isTurned[(from + length) % count]) length += 1;
    const to = (from + length) % count;
    const before = direction(segments[(from + count - 1) % count], true);
    const after = direction(segments[to], false);
    const along =
      cross(minus(corners[to], corners[from]), after) / cross(before, after);
    const meeting = plus(corners[from], before, along);
    for (let at = 0; at <= length; at += 1)
      corners[(from + at) % count] = meeting;
    step += length;
  }
  return segments.map(([a, b, c, d], index) => {
    const [from, to] = [corners[index], corners[(index + 1) % count]];
    const scale = Math.hypot(...minus(to, from)) / Math.hypot(...minus(d, a));
    return [
      from,
      plus(from, minus(b, a), scale),
      plus(to, minus(c, d), scale),
      to,
    ];
  });
}

function weigh(shapes, growth) {
  const outlines = shapes.map(outline);
  return shapes.map((segments, index) => {
    const depth = outlines.filter(
      (points, other) =>
        other !== index && isInside(outlines[index][0], points),
    ).length;
    const isClockwise = area(outlines[index]) > 0;
    const isHole = depth % 2 === 1;
    return grow(segments, isClockwise === isHole ? -growth : growth);
  });
}

function place(shapes) {
  const lift = -CAP_HEIGHT / 2;
  return shapes.map((segments) =>
    segments.map((segment) =>
      segment.map(([x, y]) => [
        (x - BOX / 2) * UNIT,
        (y - BOX / 2) * UNIT + lift,
      ]),
    ),
  );
}

const short = (value) => String(Number(value.toFixed(3)));
const write = (shapes) =>
  shapes
    .map((segments) => {
      const curves = segments.map(
        ([, ...points]) =>
          `C${points.map((point) => point.map(short).join(" ")).join(" ")}`,
      );
      return `M${segments[0][0].map(short).join(" ")}${curves.join("")}Z`;
    })
    .join("");

function template(name, drawing) {
  const variants = WEIGHTS.map(({ name: weight, growth, center }) => {
    const shapes = place(weigh(contours(drawing), growth));
    const xs = shapes.flatMap((segments) => outline(segments).map(([x]) => x));
    return {
      weight,
      center,
      path: write(shapes),
      left: center + Math.min(...xs) - MARGIN,
      right: center + Math.max(...xs) + MARGIN,
    };
  });
  const guides = Object.entries(BASELINES).flatMap(([scale, y]) => [
    `<line id="Baseline-${scale}" x1="263" x2="3036" y1="${y}" y2="${y}"/>`,
    `<line id="Capline-${scale}" x1="263" x2="3036" y1="${short(y - CAP_HEIGHT)}" y2="${short(y - CAP_HEIGHT)}"/>`,
  ]);
  const margins = variants.flatMap(({ weight, left, right }) =>
    Object.entries({ left, right }).map(
      ([side, x]) =>
        `<line id="${side}-margin-${weight}-S" x1="${short(x)}" x2="${short(x)}" y1="600.785" y2="720.121"/>`,
    ),
  );
  const symbols = variants.map(
    ({ weight, center, path }) =>
      `<g id="${weight}-S" transform="matrix(1 0 0 1 ${center} ${BASELINES.S})"><path d="${path}"/></g>`,
  );
  return `<?xml version="1.0" encoding="UTF-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="3300" height="2200">
<g id="Notes">
<rect id="artboard" style="fill:white;opacity:1" x="0" y="0" width="3300" height="2200"/>
<text id="template-version" style="fill:black" transform="matrix(1 0 0 1 3036 1933)">Template v.3.0</text>
<text id="descriptive-name" style="fill:black" transform="matrix(1 0 0 1 3036 1969)">${name}</text>
</g>
<g id="Guides" style="fill:none;stroke:#27AAE1;stroke-width:0.5">
${[...guides, ...margins].join("\n")}
</g>
<g id="Symbols">
${symbols.join("\n")}
</g>
</svg>
`;
}

const source = process.argv[2];
if (source === undefined) {
  console.error(
    "Usage: node Scripts/octicons.mjs <folder of the package @primer/octicons>",
  );
  process.exit(1);
}
const { version } = JSON.parse(
  readFileSync(join(source, "package.json"), "utf8"),
);
const resources = resolve(fileURLToPath(import.meta.url), "../../Resources");
const catalogue = join(resources, "GitHub.xcassets");
const info = { author: "xcode", version: 1 };
const json = (value) => `${JSON.stringify(value, null, 2)}\n`;
rmSync(catalogue, { recursive: true, force: true });
mkdirSync(catalogue);
writeFileSync(join(catalogue, "Contents.json"), json({ info }));
for (const [name, drawing] of Object.entries(SIGNS)) {
  const svg = readFileSync(
    join(source, "build/svg", `${drawing}-${BOX}.svg`),
    "utf8",
  );
  const path = [...svg.matchAll(/<path[^>]* d="([^"]+)"/gu)]
    .map(([, d]) => d)
    .join("");
  const folder = join(catalogue, `${name}.symbolset`);
  mkdirSync(folder);
  writeFileSync(join(folder, `${name}.svg`), template(name, path));
  writeFileSync(
    join(folder, "Contents.json"),
    json({ info, symbols: [{ filename: `${name}.svg`, idiom: "universal" }] }),
  );
}
const license = readFileSync(join(source, "LICENSE"), "utf8");
writeFileSync(
  join(resources, "Licenses/license-octicons.txt"),
  `Octicons ${version}, https://github.com/primer/octicons\n\n${license}`,
);
