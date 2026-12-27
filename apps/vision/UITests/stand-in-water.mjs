const MINUTE = 60_000;
const HOUR = 60;
const DAY = 24 * HOUR;
const WEEK = 7 * DAY;

function chances(seed) {
  let state = seed;
  const next = () => {
    state = (state * 1_664_525 + 1_013_904_223) % 4_294_967_296;
    return state / 4_294_967_296;
  };
  const around = (middle, spread) => {
    const bell = Math.sqrt(-2 * Math.log(1 - next()));
    return middle * Math.exp(spread * bell * Math.cos(2 * Math.PI * next()));
  };
  return { next, around };
}

const pairs = (lines) => {
  let before = 0;
  return lines
    .toSorted((a, b) => a[0] - b[0])
    .flatMap(([opened, time]) => {
      const gap = Math.round(opened) - before;
      before += gap;
      return [gap, time < 0 ? -1 : Math.max(1, Math.round(time))];
    });
};

function group({ open, done, hours, seed }, now) {
  const { next, around } = chances(seed);
  const [pulls, issues, threads] = open;
  const burst = now - WEEK * next();
  const old = (count, days) =>
    Array.from({ length: count }, () => {
      const age = Math.min(around(days * DAY, 1.1), 200 * DAY);
      return [now - age, -1];
    });
  const lines = { issues: [], pulls: [], dropped: [], threads: [] };
  lines.issues.push(...old(issues, 12));
  lines.pulls.push(...old(pulls, 0.9));
  lines.threads.push(...old(threads, 0.2));
  for (let index = 0; index < done; index += 1) {
    const kind = next();
    const isInBurst = next() < 0.45;
    const closed = isInBurst
      ? Math.min(now, burst + DAY * (next() + next() - 1))
      : now - WEEK * next() ** 0.8;
    const time = Math.max(2, around(hours * HOUR * (kind < 0.25 ? 6 : 1), 1.2));
    const list =
      kind < 0.25
        ? lines.issues
        : kind < 0.65
          ? lines.pulls
          : kind < 0.68
            ? lines.dropped
            : lines.threads;
    list.push([closed - time, time]);
  }
  return lines;
}

let isOff = false;
let begun = Date.now();
export const setWater = (isOn) => {
  isOff = !isOn;
};
export const hasWater = () => !isOff;
export const restoreWater = () => {
  isOff = false;
  begun = Date.now();
};

export function workOfWeek(coordinators, done) {
  const now = (WEEK + DAY / 2) * 1;
  const start = begun - now * MINUTE;
  const weights = coordinators.map(
    (_, index) => (1 + ((index * 7) % 5)) / (1 + index / 5),
  );
  const all = weights.reduce((sum, weight) => sum + weight, 0);
  const groups = coordinators.map(({ metrics = [0, 0, 0, 0] }, index) => {
    const [ready, draft, , issues] = metrics;
    const share = Math.round((done * weights[index]) / all);
    const isCalm = ready + draft + issues === 0;
    const open = [ready + draft, issues, isCalm ? 0 : (index % 3) + 1];
    const hours = 0.6 + ((index * 5) % 9);
    return group({ open, done: share, hours, seed: index + 11 }, now);
  });
  const since = Math.min(
    ...groups.flatMap((lines) =>
      Object.values(lines).flatMap((list) => list.map(([opened]) => opened)),
    ),
    0,
  );
  const shifted = groups.map((lines) =>
    Object.fromEntries(
      Object.entries(lines).map(([kind, list]) => [
        kind,
        pairs(list.map(([opened, time]) => [opened - since, time])),
      ]),
    ),
  );
  const from = start + since * MINUTE;
  return {
    start: from,
    since: begun - WEEK * MINUTE,
    groups: shifted,
    coordinators: coordinators.map(({ id }, index) => ({
      threadId: id,
      groups: [index],
    })),
  };
}

export const answerWork = (coordinators, done) => {
  const key = `${begun}-${coordinators.length}`;
  return ({ known }) => ({
    key,
    work: known === key ? null : workOfWeek(coordinators, done),
    readAt: begun,
  });
};
