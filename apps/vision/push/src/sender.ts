import type { Environment, Outcome, Push } from "./apns.js";
import type { Device, Devices } from "./devices.js";
import {
  flockState,
  inOrder,
  meantFor,
  type CoordinatorLine,
  type FlockState,
  type Queue,
  type QueueEntry,
} from "./flock.js";
import type { Work } from "./water.js";
import { alertFor, PATIENCE, REFRESH, start, update } from "./payload.js";

export interface Look {
  queue: Queue;
  coordinators: CoordinatorLine[];
  work: Work | null;
}

const SECOND = 1000;
const MINUTE = 60 * SECOND;
const HOUR = 60 * MINUTE;

export const PACE = {
  look: 30 * SECOND,
  work: 5 * MINUTE,
  urgent: MINUTE,
  slight: 5 * MINUTE,
  signOfLife: 10 * MINUTE,
  widgets: 20 * MINUTE,
  start: 8 * HOUR,
  afterRefusal: 10 * MINUTE,
  afterFailure: MINUTE,
} as const;

const REMEMBERED = 7 * 24 * HOUR;
const HOLDING_UP = new Set(["question", "secret", "approval", "plan"]);

const since = (at: number, now: number) => (at > now ? Infinity : now - at);

const rings = ({ kind, waiting }: QueueEntry) =>
  kind === "stuck" || (HOLDING_UP.has(kind) && waiting > 0);

interface News {
  now: number;
  state: FlockState;
  urgent: string;
  all: string;
  gist: string;
  ringing: QueueEntry[];
}

interface Plan {
  device: Device;
  type: Push["type"];
  isAloud: boolean;
  push: Push;
  after: Partial<Device>;
  whenGone: (device: Device) => Partial<Device>;
}

function newsOf({ queue, coordinators, work }: Look, now: number): News {
  const state = flockState(queue, coordinators, now, work);
  const { asOf: _, water: _water, backlog: _backlog, ...shown } = state;
  const { card, waiting, failing } = shown;
  const entries = inOrder(queue.entries);
  return {
    now,
    state,
    urgent: JSON.stringify([card, waiting, failing]),
    all: JSON.stringify(shown),
    gist: JSON.stringify(entries.map(({ id }) => id)),
    ringing: entries.filter(rings),
  };
}

function remembering(device: Device, { now, ringing }: News) {
  return {
    ...Object.fromEntries(
      Object.entries(device.rung ?? {}).filter(
        ([, at]) => now - at < REMEMBERED,
      ),
    ),
    ...Object.fromEntries(ringing.map(({ id }) => [id, now])),
  };
}

function planActivity(device: Device, news: News): Plan | null {
  const { now, state, urgent, all, ringing } = news;
  const { shown, rung } = device;
  const first = rung && ringing.find(({ id }) => !(id in rung));
  const alert = first ? alertFor(first) : null;
  const common = {
    app: device.app,
    environment: device.environment,
    type: "liveactivity",
    priority: alert ? 10 : 5,
    expiresAt: now + PATIENCE,
  } as const;
  const after = {
    rung: remembering(device, news),
    shown: { urgent, all, at: now },
  };

  if (device.activity) {
    const pace =
      !shown || alert || shown.urgent !== urgent
        ? PACE.urgent
        : shown.all !== all
          ? PACE.slight
          : PACE.signOfLife;
    if (shown && since(shown.at, now) < pace) return null;
    const token = device.activity;
    return {
      device,
      type: "liveactivity",
      isAloud: alert !== null,
      push: { ...common, token, body: update(state, alert) },
      after,
      whenGone: ({ activity }) =>
        activity === token ? { activity: null, shown: null } : {},
    };
  }

  const isDue =
    device.startedAt === null || since(device.startedAt, now) >= PACE.start;
  if (!device.start || !alert || !isDue) return null;
  const token = device.start;
  return {
    device,
    type: "liveactivity",
    isAloud: true,
    push: { ...common, token, body: start(state, alert, device.server) },
    after: { ...after, startedAt: now },
    whenGone: (current) => (current.start === token ? { start: null } : {}),
  };
}

function planWidgets(device: Device, { now, gist, ringing }: News) {
  const { widgets: token, shownByWidgets: before } = device;
  if (!token || !before || before.gist === gist) return null;
  const known = new Set(JSON.parse(before.gist) as string[]);
  const isUrgent = ringing.some(({ id }) => !known.has(id));
  if (since(before.at, now) < (isUrgent ? PACE.urgent : PACE.widgets))
    return null;
  const plan: Plan = {
    device,
    type: "widgets",
    isAloud: false,
    push: {
      app: device.app,
      environment: device.environment,
      token,
      type: "widgets",
      priority: isUrgent ? 10 : 5,
      expiresAt: now + HOUR,
      body: REFRESH,
    },
    after: { shownByWidgets: { gist, at: now } },
    whenGone: ({ widgets }) =>
      widgets === token ? { widgets: null, shownByWidgets: null } : {},
  };
  return plan;
}

export function createSender({
  devices,
  look,
  send,
  now = Date.now,
}: {
  devices: Devices;
  look: () => Promise<Look>;
  send: (pushes: readonly Push[]) => Promise<Outcome[]>;
  now?: () => number;
}) {
  const sent = { since: now(), silent: 0, aloud: 0, widgets: 0 };
  let lookedAt: number | null = null;
  let problem: string | null = null;
  const failures = new Map<Environment, { at: number; pause: number }>();

  const settle = async (plan: Plan, outcome: Outcome) => {
    const { device } = plan;
    if (outcome.kind === "sent") {
      sent[
        plan.type === "widgets" ? "widgets" : plan.isAloud ? "aloud" : "silent"
      ] += 1;
      await devices.change(device.device, (current) =>
        current[plan.type === "widgets" ? "widgets" : "activity"] ===
        device[plan.type === "widgets" ? "widgets" : "activity"]
          ? plan.after
          : {},
      );
      return;
    }
    if (outcome.kind === "gone") {
      await devices.change(device.device, plan.whenGone);
      return;
    }
    problem = `Apple: ${outcome.reason}`;
    const pause =
      outcome.kind === "refused" ? PACE.afterRefusal : PACE.afterFailure;
    failures.set(device.environment, { at: now(), pause });
  };

  return {
    status: () => ({ lookedAt, problem, sent: { ...sent } }),

    async round(): Promise<number> {
      const time = now();
      const everyone = devices.all(time).filter(({ environment }) => {
        const failure = failures.get(environment);
        return !failure || since(failure.at, time) >= failure.pause;
      });
      if (everyone.length === 0) return PACE.look;

      let seen: Look;
      try {
        seen = await look();
      } catch (error) {
        problem = `Decisions: ${error instanceof Error ? error.message : "no answer"}`;
        return PACE.look;
      }
      lookedAt = now();
      const held = seen.queue.held
        .map(({ sendsAt }) => sendsAt - lookedAt!)
        .filter((left) => left > 0);
      if (held.length > 0)
        return Math.min(PACE.look, Math.max(...held) + SECOND);

      const known = new Map<Device["kind"], News>();
      const newsFor = ({ kind }: Device) => {
        const queue = meantFor(seen.queue, kind);
        const news = known.get(kind) ?? newsOf({ ...seen, queue }, lookedAt!);
        known.set(kind, news);
        return news;
      };
      problem = null;
      const plans: Plan[] = [];
      for (const device of everyone) {
        const news = newsFor(device);
        const activity = planActivity(device, news);
        const widgets = planWidgets(device, news);
        if (activity) plans.push(activity);
        if (widgets) plans.push(widgets);
        const isFirst = device.rung === null && !activity;
        const cannotTell = !device.activity && !activity;
        const isNewToWidgets = device.widgets && !device.shownByWidgets;
        if (isFirst || cannotTell || isNewToWidgets)
          await devices.change(device.device, () => ({
            ...(isFirst || cannotTell
              ? { rung: remembering(device, news) }
              : {}),
            ...(isNewToWidgets
              ? { shownByWidgets: { gist: news.gist, at: news.now } }
              : {}),
          }));
      }
      const outcomes =
        plans.length > 0 ? await send(plans.map(({ push }) => push)) : [];
      for (const [index, plan] of plans.entries())
        await settle(plan, outcomes[index]!);
      return PACE.look;
    },
  };
}
