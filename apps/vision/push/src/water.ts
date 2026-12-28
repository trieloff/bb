export interface Work {
  start: number;
  groups: {
    issues: number[];
    pulls: number[];
    dropped: number[];
    threads: number[];
  }[];
}

export interface Water {
  water: string;
  backlog: number;
}

const DAYS = 7;
const DAY = 24 * 60;
const MOMENTS = 64;
const LAYERS = 6;
const SHORTEST = 60;
const LONGEST = 84 * DAY;
const STEP = Math.log(LONGEST / SHORTEST) / LAYERS;

const layerOf = (minutes: number) =>
  Math.min(
    LAYERS - 1,
    Math.max(
      0,
      Math.floor(Math.log(Math.max(minutes, SHORTEST) / SHORTEST) / STEP),
    ),
  );

function spansOf({ groups }: Work): [opened: number, closed: number][] {
  return groups.flatMap(({ issues, pulls, dropped, threads }) =>
    [issues, pulls, dropped, threads].flatMap((pairs) => {
      const spans: [number, number][] = [];
      let opened = 0;
      for (let at = 0; at + 1 < pairs.length; at += 2) {
        opened += pairs[at]!;
        const time = pairs[at + 1]!;
        spans.push([opened, time < 0 ? Infinity : opened + time]);
      }
      return spans;
    }),
  );
}

export function waterOf(work: Work, at: number): Water | null {
  const now = (at - work.start) / 60_000;
  const time = (x: number) =>
    now - (2 ** ((1 - x) * Math.log2(1 + DAYS)) - 1) * DAY;
  const spans = spansOf(work);
  const isOpen = ([opened, closed]: [number, number]) =>
    opened <= now && closed > now;

  const moments = Array.from({ length: MOMENTS }, () =>
    Array.from({ length: LAYERS }, () => 0),
  );
  const edges = Array.from({ length: MOMENTS }, (_, moment) =>
    time(Math.max(0, moment - 0.5) / (MOMENTS - 1)),
  );
  for (const span of spans) {
    const [opened, closed] = span;
    const layer = layerOf(Math.min(closed, now) - opened);
    for (const [moment, from] of edges.entries()) {
      const to = edges[moment + 1];
      if (to === undefined) {
        if (isOpen(span)) moments[moment]![layer]! += 1;
        continue;
      }
      const open = Math.min(to, closed) - Math.max(from, opened);
      if (open > 0) moments[moment]![layer]! += open / (to - from);
    }
  }

  const heights = moments.map((layers) =>
    layers.map((_, layer) =>
      layers.slice(layer).reduce((sum, count) => sum + count, 0),
    ),
  );
  const most = Math.max(...heights.map(([top]) => top!));
  if (most === 0) return null;
  const bytes = heights.flatMap((layers) =>
    layers.map((height) => Math.round((height / most) * 255)),
  );
  return {
    water: Buffer.from(bytes).toString("base64"),
    backlog: spans.filter(isOpen).length,
  };
}
