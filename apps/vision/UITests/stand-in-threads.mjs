import { drop } from "./stand-in-decisions.mjs";
import { PUT_AWAY } from "./stand-in-looks.mjs";
import { hear } from "./stand-in-pending.mjs";
import { oldThreads, searchThreads } from "./stand-in-search.mjs";
import { place } from "./stand-in-side.mjs";
import { answerWork } from "./stand-in-water.mjs";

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
    alsoFor: ["proj_kites"],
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
  thr_demo00000002: [231, "open", "ready_to_merge", checks("passing")],
  thr_demo00000003: [229, "open", "checks_failed", checks("failing", 2)],
  thr_settled_0: [205, "merged", "merged", checks("passing")],
};

const minutesAgo = (minutes) => Date.now() - minutes * MINUTE;

const changes = new Map();
const change = (id, fields) => {
  changes.set(id, { ...changes.get(id), ...fields });
  return [{ ok: true }];
};

export const changesOf = (id) => changes.get(id);

const sent = [];
const snoozes = new Map();
const steps = new Map();
const expanded = new Set();
const coordinating = new Map();
const merged = new Set();
const levels = new Map();

let refusesPins = false;
export const refusePins = () => (refusesPins = true);

const pinKey = (number) => number.toFixed(12);
const placeOf = (id, otherwise) => {
  const key = changes.get(id)?.pinSortKey;
  return key?.startsWith("0.") ? Number(key) : otherwise;
};

function placePin(id, { previousThreadId, nextThreadId }) {
  hear({ placed: id, after: previousThreadId, before: nextThreadId });
  if (refusesPins)
    return [{ code: "conflict", message: "Another one is there now." }, 409];
  const [above, below] = [
    placeOf(previousThreadId, 0),
    placeOf(nextThreadId, 1),
  ];
  return change(id, { pinSortKey: pinKey((above + below) / 2) });
}

export function pin(id) {
  const places = [...changes.keys()].map((other) => placeOf(other, 1));
  const pinSortKey = pinKey(Math.min(1, ...places) / 2);
  return change(id, { pinnedAt: Date.now(), pinSortKey });
}

let model;
let flock = [];
let flockWorkers = [];

export function setFlock(coordinators, workers) {
  flock = coordinators;
  flockWorkers = workers;
  for (const { id } of coordinators) coordinating.set(id, true);
}
let shown = [];

export function restoreThreads() {
  for (const kept of [
    changes,
    snoozes,
    steps,
    expanded,
    coordinating,
    merged,
    levels,
  ])
    kept.clear();
  sent.length = 0;
  refusesPins = false;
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
  shown = project.threads;
  const known = project.threads.map((thread) => ({
    ...thread,
    archivedAt: null,
    environmentId: thread.environmentId ?? `env_${thread.id}`,
    ...changes.get(thread.id),
  }));
  const more = [
    ...live,
    ...children,
    ...coordinators,
    ...flock,
    ...flockWorkers,
    ...settled,
  ];
  project.threads = [...known, ...more.map(threadOf)].filter(isListed);
  bootstrap.projects.push({
    ...project,
    ...shop,
    threads: others.map(threadOf).filter(isListed),
  });
  return bootstrap;
}

const allThreads = () => [
  ...shown.map((thread) => ({
    ...thread,
    archivedAt: null,
    ...changes.get(thread.id),
  })),
  ...[...live, ...children, ...others, ...coordinators, ...settled].map(
    threadOf,
  ),
  ...oldThreads.map(({ id, title, isInShop, archivedAgo }) => {
    const minutes = archivedAgo / MINUTE;
    const project = isInShop ? shop : demo;
    return threadOf({ id, title, project, age: minutes, settledFor: minutes });
  }),
];

export function archivedThreads(params) {
  const parent = params.get("parentThreadId");
  const project = params.get("projectId");
  const ids = params.get("threadIds")?.split(",");
  const offset = Number(params.get("offset") ?? 0);
  const limit = Number(params.get("limit") ?? 100);
  return allThreads()
    .filter((thread) => !thread.isDeleted && thread.archivedAt !== null)
    .filter((thread) => !parent || thread.parentThreadId === parent)
    .filter((thread) => !project || thread.projectId === project)
    .filter((thread) => ids?.includes(thread.id) ?? true)
    .sort((a, b) => b.archivedAt - a.archivedAt)
    .slice(offset, offset + limit);
}

export const countThreads = () => ({
  total: allThreads().filter((thread) => !thread.isDeleted).length,
});

export const foundThreads = (params) =>
  searchThreads(
    allThreads().filter((thread) => !thread.isDeleted),
    params,
  );

const titles = {
  214: "Move billing plan by plan",
  208: "Build with the new iOS SDK",
  211: "Onboarding in three steps",
  87: "Keep coupons in the cart",
  231: "Wait for the cart before paying",
  229: "Search in the background",
  205: "Fix the footer links",
};

const threadOfEnvironment = (key) => key.replace("env_", "");

function pullRequests({ keys }) {
  const rows = keys.map((key) => {
    const id = threadOfEnvironment(key);
    const pull = pulls[id];
    if (!pull) return [key, { outcome: "absent" }];
    const [number, opened, attention, checks] = pull;
    const state = merged.has(id) ? "merged" : opened;
    const url = `https://github.com/example/demo/pull/${number}`;
    const pullRequest = {
      number,
      title: titles[number],
      url,
      state,
      attention,
      checks,
      mergeability: {
        state: attention === "ready_to_merge" ? "mergeable" : "blocked",
      },
    };
    return [key, { outcome: "available", pullRequest }];
  });
  return Object.fromEntries(rows);
}

export const pullRequestAnswers = {
  pullRequests,
  merge({ environmentId, method }) {
    hear({ merge: environmentId, method });
    merged.add(threadOfEnvironment(environmentId));
    return { message: "Pull request merge started" };
  },
  refresh: () => ({ ok: true }),
};

export function gitStatus({ keys }) {
  const allChanges = {
    insertions: 340,
    deletions: 82,
    lineStatsComplete: true,
    fileCount: 12,
  };
  return Object.fromEntries(
    keys.map((key) => [
      key,
      {
        outcome: "available",
        workspace: { allChanges, mergeBase: { mergeBaseBranch: "main" } },
      },
    ]),
  );
}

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

const putAway = {
  id: PUT_AWAY,
  title: "Measure the contrast of all pages",
  age: 300,
  settledFor: 290,
};

export const listedThread = (id) =>
  id === PUT_AWAY
    ? threadOf(putAway)
    : [...allThreads(), ...[...flock, ...flockWorkers].map(threadOf)].find(
        (thread) => thread.id === id && !thread.isDeleted,
      );

export function aboutThread(path) {
  if (path === "/api/v1/hosts")
    return [
      {
        id: "host_studio",
        name: "Studio Mac",
        type: "persistent",
        status: "connected",
      },
    ];
  if (!path.startsWith("/api/v1/environments/")) return null;
  return {
    hostId: "host_studio",
    branchName: "dark-theme",
    isWorktree: true,
    ...place,
  };
}

export const leaveUnread = (id) =>
  change(id, { lastReadAt: minutesAgo(1), latestAttentionAt: Date.now() });

export const setAtWork = (id) =>
  change(id, {
    status: "active",
    runtime: { displayStatus: "active", failure: null },
    statusChangedAt: Date.now() - 42_000,
  });

export const setParent = (id, parentThreadId) => change(id, { parentThreadId });

export const withPlace = (thread) => ({
  ...thread,
  workEnvironmentIds: [`env_${thread.id}`],
});

export const withChanges = (thread) => ({
  ...thread,
  environmentId: thread.environmentId ?? `env_${thread.id}`,
  ...changes.get(thread.id),
});

export const shelfSettings = {
  ok: true,
  values: { groupThreadsByProject: true },
};

const lifecycle = () => ({
  ok: true,
  rows: [...snoozes].map(([threadId, row]) => ({ threadId, ...row })),
});

export const shelfAnswers = {
  listWork: (input) =>
    answerWork(
      [...coordinating]
        .filter(([, isOne]) => isOne)
        .map(
          ([threadId]) =>
            [...coordinators, ...flock].find(({ id }) => id === threadId) ?? {
              id: threadId,
              metrics: [2, 1, 0, 9],
            },
        ),
      260,
    )(input),
  listCoordinators: () => ({
    coordinators: [...coordinating]
      .filter(([, isOne]) => isOne)
      .map(([threadId]) => {
        const known = [...coordinators, ...flock].find(
          ({ id }) => id === threadId,
        );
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
          projectIds: [(known?.project ?? demo).id, ...(known?.alsoFor ?? [])],
          title: known?.title,
          isWorking: known?.status === "active",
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
          threadStats: known
            ? null
            : { scope: "workers", resolved: 7, mttr: week },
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
export const noteSent = (thread, body) =>
  sent.push({ thread, text: body.input[0].text, ...body });

const familyOf = (id) => [
  id,
  ...children.filter(({ parent }) => parent === id).map((child) => child.id),
];

export const makeLatest = (id) =>
  change(id, { latestAttentionAt: Date.now() + HOUR });

export const threadRoutes = {
  "GET child-summary": (id) => {
    const count = familyOf(id).length - 1;
    return [{ nonDeletedChildCount: count, unarchivedDescendantCount: count }];
  },
  "POST read": (id) => change(id, { lastReadAt: Date.now() }),
  "POST stop": (id) => {
    hear({ stop: id });
    return change(id, {
      status: "idle",
      runtime: { displayStatus: "idle", failure: null },
    });
  },
  "POST unread": (id) => change(id, { lastReadAt: 0 }),
  "POST pin": pin,
  "PATCH pin-order": placePin,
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
  "DELETE ": (id, body) =>
    body.childThreadsConfirmed === true
      ? change(id, { isDeleted: true })
      : [{ code: "conflict", message: "Confirm the child threads." }, 409],
};
