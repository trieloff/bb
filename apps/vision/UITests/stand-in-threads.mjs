import { drop } from "./stand-in-decisions.mjs";

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;

const demo = { id: "proj_demo00000001", name: "demo-app" };
const shop = { id: "proj_demo00000002", name: "storefront" };

const live = [
  { title: "Migrate billing to the new API", status: "active" },
  { title: "Review the release notes", asks: true, age: 3 },
  { title: "Upgrade the iOS build", status: "error", isUnread: true, age: 12 },
  { title: "Write onboarding docs", isUnread: true, age: 25 },
  { title: "Profile the slow dashboard", status: "active" },
].map((thread, index) => ({ id: `thr_live_${index}`, ...thread }));

const children = [
  { title: "Move the invoices", status: "active", parent: "thr_live_0" },
  { title: "Check the tax rates", parent: "thr_live_0", age: 55 },
].map((thread, index) => ({ id: `thr_child_${index}`, ...thread }));

const others = [
  { title: "Make the cart remember coupons", isUnread: true, age: 190 },
  { title: "Load product photos lazily", age: 1500 },
  { title: "Try the new checkout", age: 2900, snoozedFor: 18 * HOUR },
].map((thread, index) => ({
  id: `thr_shop_${index}`,
  project: shop,
  ...thread,
}));

const settled = [
  { title: "Fix the broken footer links", age: 40, settledFor: 35 },
  { title: "Rename the pricing page", age: 300, settledFor: 290 },
  { title: "Find the old pricing links", age: 310, parent: "thr_settled_1" },
].map((thread, index) => ({
  id: `thr_settled_${index}`,
  settledFor: 290,
  ...thread,
}));

const week = [null, 0.4, 0.6, 2.5, 1.2, null, 0.8, 0.5, 3, 9, 14, 6, 21, 40];
const coordinators = [
  {
    title: "Webshop Coordinator",
    status: "active",
    headline: "Triage plan for the open issues waits on two answers",
    openQuestions: 2,
    metrics: [3, 1, 0, 90, 6.4, 14],
    mttr: week,
  },
  {
    title: "Billing Coordinator",
    isUnread: true,
    age: 70,
    headline: "Queue 214 once CI is green",
    openQuestions: 0,
    metrics: [2, 0, 2, 9, 1.5, 6],
    mttr: week.map((hours) => hours && hours / 20),
  },
  {
    title: "Release Agent",
    headline: "Waiting for the next release",
    openQuestions: 0,
    metrics: [0, 0, 0, 2, 0, null],
    mttr: [],
  },
].map((thread, index) => ({ id: `thr_coordinator_${index}`, ...thread }));

const checks = (state, failedCount = 0, pendingCount = 0) => ({
  state,
  failedCount,
  pendingCount,
});
const pulls = {
  thr_live_0: [214, "draft", "checks_pending", checks("pending", 0, 3)],
  thr_live_2: [208, "open", "checks_failed", checks("failing", 2)],
  thr_live_3: [211, "open", "ready_to_merge", checks("passing")],
  thr_shop_0: [87, "open", "conflicts", checks("passing")],
  thr_settled_0: [205, "merged", "merged", checks("passing")],
};

const minutesAgo = (minutes) => Date.now() - minutes * MINUTE;

const changes = new Map();
const change = (id, fields) => {
  changes.set(id, { ...changes.get(id), ...fields });
  return [{ ok: true }];
};

export const changesOf = (id) => changes.get(id);

const levels = new Map();
const sent = [];
const snoozes = new Map();
const steps = new Map();
const expanded = new Set();
const coordinating = new Map();

let model;

export function restoreThreads() {
  for (const kept of [changes, levels, snoozes, steps, expanded, coordinating])
    kept.clear();
  sent.length = 0;
  for (const { id, snoozedFor } of others) {
    if (snoozedFor)
      snoozes.set(id, {
        snoozedUntil: Date.now() + snoozedFor,
        snoozedAt: minutesAgo(60),
      });
  }
  for (const { id } of coordinators) coordinating.set(id, true);
  model = undefined;
}
restoreThreads();
const threadOf = (thread) => {
  const { id, title, status, asks, isUnread, parent, age = 0 } = thread;
  const at = minutesAgo(age);
  return {
    ...model,
    id,
    title,
    projectId: (thread.project ?? demo).id,
    parentThreadId: parent ?? null,
    environmentId: `env_${id}`,
    hasPendingInteraction: asks === true,
    runtime: { displayStatus: status ?? "idle", failure: null },
    latestAttentionAt: at,
    lastReadAt: isUnread ? 0 : at,
    createdAt: at,
    updatedAt: at,
    archivedAt: thread.settledFor ? minutesAgo(thread.settledFor) : null,
    ...changes.get(id),
  };
};
const isListed = (thread) => !thread.isDeleted && thread.archivedAt === null;

export function withThreads(bootstrap) {
  const [project] = bootstrap.projects;
  model ??= project.threads[1];
  const known = project.threads.map((thread) => ({
    ...thread,
    archivedAt: null,
    ...changes.get(thread.id),
  }));
  const more = [...live, ...children, ...coordinators, ...settled];
  project.threads = [...known, ...more.map(threadOf)].filter(isListed);
  bootstrap.projects.push({
    ...project,
    ...shop,
    threads: others.map(threadOf).filter(isListed),
  });
  return bootstrap;
}

export function archivedThreads() {
  return [...live, ...children, ...others, ...coordinators, ...settled]
    .map(threadOf)
    .filter((thread) => !thread.isDeleted && thread.archivedAt !== null)
    .sort((a, b) => b.archivedAt - a.archivedAt);
}

export function pullRequests({ keys }) {
  const rows = keys.map((key) => {
    const pull = pulls[key.replace("env_", "")];
    if (!pull) return [key, { outcome: "absent" }];
    const [number, state, attention, checks] = pull;
    const url = `https://github.com/example/demo/pull/${number}`;
    const title = "A pull request";
    const pullRequest = { number, title, url, state, attention, checks };
    return [key, { outcome: "available", pullRequest }];
  });
  return Object.fromEntries(rows);
}

export const shelfSettings = {
  ok: true,
  values: { groupThreadsByProject: true },
};

const lifecycle = () => ({
  ok: true,
  rows: [...snoozes].map(([threadId, row]) => ({ threadId, ...row })),
});

export const shelfAnswers = {
  listCoordinators: () => ({
    coordinators: [...coordinating]
      .filter(([, isOne]) => isOne)
      .map(([threadId]) => {
        const known = coordinators.find(({ id }) => id === threadId);
        const [
          prOpen,
          prDraft,
          prFailing,
          issuesOpen,
          closedPerDay,
          drainDays,
        ] = known?.metrics ?? [];
        const { mttr } = known ?? {};
        return {
          threadId,
          headline: known?.headline ?? null,
          openQuestions: known?.openQuestions ?? 0,
          openThreads: 1,
          metrics: known
            ? {
                prOpen,
                prDraft,
                prFailing,
                issuesOpen,
                closedPerDay,
                drainDays,
                mttr,
              }
            : null,
        };
      }),
  }),
  setCoordinator({ threadId, value }) {
    coordinating.set(threadId, value === "on");
    return { ok: true, isCoordinator: value === "on" };
  },
  listLifecycle: () => ({
    ...lifecycle(),
    backoff: [...steps].map(([threadId, step]) => ({ threadId, ...step })),
    weekdayOnlyProjectIds: [],
  }),
  snooze({ threadId, snoozedUntil }) {
    snoozes.set(threadId, { snoozedUntil, snoozedAt: Date.now() });
    return lifecycle();
  },
  quickSnooze({ threadId }) {
    const ladderStep = (steps.get(threadId)?.ladderStep ?? -1) + 1;
    const snoozedUntil = Date.now() + 18 * HOUR * (ladderStep + 1);
    steps.set(threadId, { ladderStep, snoozedAt: Date.now() });
    snoozes.set(threadId, { snoozedUntil, snoozedAt: Date.now() });
    drop(threadId);
    return { ...lifecycle(), snoozedUntil };
  },
  unsnooze({ threadId }) {
    snoozes.delete(threadId);
    return lifecycle();
  },
  listAutomationThreads: () => ({ threadIds: [] }),
  listCollapsedThreads: ({ familyIds }) => ({
    threadIds: familyIds.filter((id) => !expanded.has(id)),
  }),
  setThreadCollapsed({ threadId, collapsed }) {
    if (collapsed) expanded.delete(threadId);
    else expanded.add(threadId);
    return { expandedThreadIds: [...expanded] };
  },
};

export const sentMessages = () => sent;

export const notificationAnswers = {
  "threadNotifications.keyed": ({ keys }) =>
    Object.fromEntries(
      keys.map((key) => [
        key,
        { own: levels.get(key) ?? "inherit", ancestorCap: null },
      ]),
    ),
  "threadNotifications.set"({ threadId, level }) {
    levels.set(threadId, level);
    return { own: level, ancestorCap: null };
  },
};

const familyOf = (id) => [
  id,
  ...children.filter(({ parent }) => parent === id).map((child) => child.id),
];

export const threadRoutes = {
  "GET child-summary": (id) => {
    const count = familyOf(id).length - 1;
    return [{ nonDeletedChildCount: count, unarchivedDescendantCount: count }];
  },
  "POST read": (id) => change(id, { lastReadAt: Date.now() }),
  "POST unread": (id) => change(id, { lastReadAt: 0 }),
  "POST pin": (id) => change(id, { pinnedAt: Date.now(), pinSortKey: "a" }),
  "POST unpin": (id) => change(id, { pinnedAt: null, pinSortKey: null }),
  "POST title/regenerate": () => [
    { code: "unavailable", message: "No title service is available." },
    503,
  ],
  "POST archive-all": (id) => {
    const archivedThreadIds = familyOf(id);
    for (const member of archivedThreadIds)
      change(member, { archivedAt: Date.now() });
    return [{ ok: true, archivedThreadIds }];
  },
  "POST unarchive": (id) => change(id, { archivedAt: null }),
  "PATCH ": (id, body) => change(id, body),
  "POST send": (id, { input, mode }) => {
    sent.push({ thread: id, text: input[0].text, mode });
    return [{ ok: true }];
  },
  "DELETE ": (id, body) =>
    body.childThreadsConfirmed === true
      ? change(id, { isDeleted: true })
      : [{ code: "conflict", message: "Confirm the child threads." }, 409],
};
