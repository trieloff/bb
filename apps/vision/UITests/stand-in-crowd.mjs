import {
  countsOf,
  hasRows,
  hear,
  setPending,
  workOf,
} from "./stand-in-pending.mjs";
import { changesOf } from "./stand-in-threads.mjs";
import { answerWork } from "./stand-in-water.mjs";

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

const NAMES = [
  ["Harbor", "Web shop", "Dark theme waits for a color", [5, 2, 2, 12], 30],
  ["Cedar", "Payments", "Payment tests wait for a key", [2, 1, 1, 6], 6],
  ["Fern", "Build machines", "Wants to delete old builds", [1, 0, 0, 3], 2],
  ["Quill", "Editor", "A plan is ready to read", [2, 0, 0, 9], 0.8],
  ["Lantern", "Manual", "Docs can go out", [3, 0, 0, 7], 4],
  ["Meadow", "Uploads", "Upload is in review", [2, 1, 2, 10], 41],
  ["Orchard", "Mobile app", "Search index, second pass", [4, 1, 0, 31], 9],
  ["Kestrel", "Sign-in", "Both redirects fixed", [1, 0, 0, 5], 1.4],
  ["Nimbus", "Servers", "Moving the test servers", [0, 1, 0, 4], 12],
  ["Hazel", "Translations", "French is under way", [1, 0, 0, 8], 5],
  ["Falcon", "Releases", "Notes for 3.2 are written", [2, 0, 0, 2], 3],
  ["Poppy", "Mail", "Logos get a light edge", [1, 0, 0, 6], 0.5],
  ["Birch", "Reports", null, [0, 0, 1, 14], 26],
  ["Dune", "Load tests", "Waits for the sale", [0, 2, 0, 3], 7],
];
const CALM =
  "Alder Aspen Basil Bramble Clover Coral Ember Finch Flint Garnet Heron Iris Ivy Juniper Larch Lichen Lotus Maple Marlin Moss Nettle Opal Osprey Pebble Plover Reed Robin Saffron Sorrel Thistle Wren".split(
    " ",
  );

const wave = (seed, level) =>
  Array.from({ length: 14 }, (_, day) => {
    const value = Math.sin(seed * 7.3 + day * 1.7) + Math.sin(seed + day * 0.6);
    return (seed + day) % 9 === 4 ? null : level * 1.6 ** value;
  });

const coordinators = [
  ...NAMES.map(([name, project, headline, metrics, level], index) => ({
    id: `thr_coord_${name.toLowerCase()}`,
    name,
    project,
    headline,
    metrics,
    mttr: wave(index + 1, level),
  })),
  ...CALM.map((name, index) => ({
    id: `thr_coord_${name.toLowerCase()}`,
    name,
    project: `${name} tools`,
    headline: null,
    metrics: index % 3 === 0 ? [0, 0, 0, 1 + (index % 4)] : [0, 0, 0, 0],
    mttr: index % 5 === 0 ? [] : wave(index + 20, 0.3 + (index % 7)),
  })),
];

const work = [
  ["Harbor", null, 1, { todo: "Running checkout tests" }],
  [
    "Orchard",
    "Search index, second pass",
    12,
    { todo: "Reading the old index" },
  ],
  ["Nimbus", "Move the test servers", 8, { command: "Wait for the restart" }],
  ["Hazel", "Translate the new pages", 31, { todo: "French, page by page" }],
  [
    "Meadow",
    "Upload large files in parts",
    44,
    { command: "Run the upload tests" },
  ],
  ["Falcon", "Release notes for 3.2", 52, { todo: "Collect what changed" }],
  ["Birch", "Why is the build slow?", 66, { command: "Time each step" }],
  ["Dune", "Load test for the sale", 95, { command: "Send 400 orders" }],
  [
    "Poppy",
    "Larger type in the reader",
    190,
    { todo: "Compare the two sizes" },
  ],
];

const news = [
  [
    "Kestrel",
    "Fix the login redirect",
    11,
    "**Done.** It was the old cookie name, both tests pass.",
    [118, "open", "ready_to_merge", "passing"],
  ],
  [
    "Harbor",
    "New cart page",
    13,
    "PR #231 is open, all checks are green.",
    [231, "open", "queued", "passing"],
    ["Cart on a phone", "Empty cart", "Coupons", "Prices in the cart", "Undo"],
  ],
  [
    "Cedar",
    "Retry a payment that failed",
    26,
    "The second attempt goes out after ten minutes. One test still fails, as it waits for the key.",
    [207, "open", "checks_failed", "failing"],
  ],
  [
    "Orchard",
    "Show pictures while they load",
    47,
    "## Pictures\n\nThey fade in now. On a slow line a small one comes first.",
    [233, "draft", "none", "pending"],
  ],
  ["Quill", null, 58, "The plan has four steps. The first can start today."],
  ["Quill", "Compare three editors", 64, "The second one opens fastest."],
  ["Lantern", null, 75, "All pages are written, and the links are checked."],
  ["Lantern", "Pictures for the manual", 82, "Six are new, two are redrawn."],
  [
    "Meadow",
    "Name the files people upload in a way that says who sent them and when",
    96,
    "Files are now called by date and sender.",
    [198, "merged", "merged", "passing"],
  ],
  ["Birch", "Add the weekly chart", 140, "The chart is in the report."],
  ["Poppy", "Dark theme for mail", 200, "Logos get a light edge on dark."],
  ["Fern", null, 260, "38 builds are older than a year."],
  ["Fern", "Measure the free space", 270, "There's room for nine more days."],
  ["Moss", null, 300, "Nothing is left to do."],
  ["Dune", "Test the backup", 1500, "It takes four minutes to come back."],
  ["Falcon", "Sign the installer", 3100, "The new certificate works."],
];

const pinned = [
  {
    title: "Weekly numbers",
    project: "Reports",
    due: 3,
    said: "Orders are up by a tenth, and so are the visits. Returns stay where they were, but the report for Monday still lacks two shops.",
  },
  {
    title: "Release 3.2",
    project: "Releases",
    pending: { queue: ["next"], work: ["command"] },
    members: [
      ["Sign the packages", { running: 4 }],
      ["Write to the testers", { age: 2 * HOUR }],
    ],
  },
  { title: "Ideas for the shop", project: "Web shop" },
];

let model;
const seen = new Set();

export function readInCrowd(id) {
  seen.add(id);
}

export const projectID = (name) =>
  `proj_${name.toLowerCase().replaceAll(/\W/gu, "_")}`;
const threadID = (title) =>
  `thr_${title.toLowerCase().replaceAll(/\W+/gu, "_").slice(0, 40)}`;
const coordinatorOf = (name) =>
  coordinators.find((coordinator) => coordinator.name === name);

function thread(id, title, project, { parent, running, unread, age, pin }) {
  const at = Date.now() - (age ?? 3 * DAY + 40 * MINUTE);
  return {
    ...model,
    id,
    title,
    projectId: projectID(project),
    parentThreadId: parent ?? null,
    environmentId: `env_${id}`,
    hasPendingInteraction: false,
    runtime: {
      displayStatus: running === undefined ? "idle" : "active",
      failure: null,
    },
    latestAttentionAt: at,
    lastReadAt: unread && !seen.has(id) ? 0 : at,
    createdAt: at,
    updatedAt: at,
    statusChangedAt: running === undefined ? at : Date.now() - running * MINUTE,
    pinnedAt: pin ? 1 : null,
    pinSortKey: pin ?? null,
    archivedAt: null,
    ...countsOf(id),
    ...changesOf(id),
  };
}

function threads() {
  const all = coordinators.map(({ id, name, project }) => {
    const running = work.find(([of, title]) => of === name && title === null);
    const said = news.find(([of, title]) => of === name && title === null);
    return thread(id, `${name} Coordinator`, project, {
      running: running?.[2],
      unread: said !== undefined,
      age: said && said[2] * MINUTE,
    });
  });
  const child = (name, title, state) => {
    const { id, project } = coordinatorOf(name);
    return thread(threadID(title), title, project, { parent: id, ...state });
  };
  for (const [name, title, running] of work)
    if (title) all.push(child(name, title, { running }));
  for (const [name, title, age, , , members = []] of news) {
    if (!title) continue;
    all.push(child(name, title, { unread: true, age: age * MINUTE }));
    for (const member of members)
      all.push(
        child(name, member, { parent: threadID(title), age: age * MINUTE }),
      );
  }
  for (const [index, one] of pinned.entries()) {
    const { title, project, said, members = [] } = one;
    const id = threadID(title);
    const pin = `a${index}`;
    const unread = said !== undefined;
    all.push(thread(id, title, project, { pin, age: DAY, unread }));
    for (const [name, state] of members)
      all.push(thread(threadID(name), name, project, { parent: id, ...state }));
  }
  return all;
}

export const threadInCrowd = (id) => threads().find((one) => one.id === id);

const answered = new Set();

export function beginCrowd() {
  answered.clear();
  seen.clear();
  for (const { title, pending } of pinned)
    if (pending) setPending(threadID(title), pending);
}

export function withCrowd(bootstrap) {
  const [project] = bootstrap.projects;
  model ??= project.threads[1];
  const all = threads().filter((one) => one.archivedAt === null);
  const names = [...new Set(coordinators.map((one) => one.project))];
  bootstrap.projects.push(
    ...names.map((name) => ({
      ...project,
      id: projectID(name),
      name,
      threads: all.filter((one) => one.projectId === projectID(name)),
    })),
  );
  return bootstrap;
}

const entry = (name, kind, minutes, text, waiting = 0, thread = null) => {
  const { id, project } = coordinatorOf(name);
  const title = `${name} Coordinator`;
  const threadId = thread === null ? id : threadID(thread);
  return {
    id: `queue_${threadId}`,
    kind,
    threadId,
    projectId: projectID(project),
    projectName: project,
    title: thread ?? title,
    coordinator: thread === null ? { threadId: id, title } : null,
    since: Date.now() - minutes * MINUTE,
    text,
    short: null,
    detail: null,
    options: [],
    recommended: null,
    multiSelect: false,
    allowsText: true,
    waiting,
    questions: null,
    source: { type: "thread" },
  };
};

const changed = {
  "Fix the login redirect": [48, 12],
  "New cart page": [1240, 86],
  "Release 3.2": [18, 4],
  "Search index, second pass": [310, 95],
};
const pictures = {
  "New cart page": "phone-light",
  "Release 3.2": "home-dark",
  "Show pictures while they load": "home-light",
};
const byThread = (of) =>
  Object.fromEntries(
    Object.entries(of).map(([title, value]) => [threadID(title), value]),
  );
const changesInCrowd = byThread(changed);
const picturesInCrowd = byThread(pictures);

const pullsOf = Object.fromEntries(
  news.flatMap(([name, title, , , pull]) =>
    pull ? [[title ? threadID(title) : coordinatorOf(name).id, pull]] : [],
  ),
);

export const crowdAnswers = {
  "bb--git": {
    status: ({ keys }) =>
      Object.fromEntries(
        keys.map((key) => {
          const [insertions, deletions] = changesInCrowd[
            key.replace("env_", "")
          ] ?? [0, 0];
          const fileCount = Math.ceil(insertions / 40);
          const allChanges = { insertions, deletions, fileCount };
          return [key, { outcome: "available", workspace: { allChanges } }];
        }),
      ),
  },
  "bb--github-pr-status": {
    pullRequests: ({ keys }) =>
      Object.fromEntries(
        keys.map((key) => {
          const pull = pullsOf[key.replace("env_", "")];
          if (!pull) return [key, { outcome: "absent" }];
          const [number, state, attention, checks] = pull;
          const pullRequest = {
            number,
            title: "A pull request",
            url: `https://github.com/example/demo/pull/${number}`,
            state,
            attention,
            inMergeQueue: attention === "queued",
            checks: {
              state: checks,
              totalCount: 8,
              passedCount: { passing: 8, failing: 6 }[checks] ?? 5,
              failedCount: checks === "failing" ? 2 : 0,
              pendingCount: checks === "pending" ? 3 : 0,
            },
          };
          return [key, { outcome: "available", pullRequest }];
        }),
      ),
  },
  automations: {
    automations_list: ({ targetThreadId }) =>
      pinned
        .filter(({ title, due }) => due && threadID(title) === targetThreadId)
        .map(({ due }) => {
          const next = new Date();
          next.setDate(next.getDate() + due);
          next.setHours(8, 0, 0, 0);
          return {
            id: `auto_${targetThreadId}`,
            name: "Collect the numbers",
            enabled: true,
            nextRunAt: next.getTime(),
          };
        }),
  },
  decisions: {
    listWork: (input) => answerWork(coordinators, 3300)(input),
    listQueue: () => ({
      entries: [
        entry("Harbor", "question", 3, "Which teal should it use?", 3),
        entry("Cedar", "secret", 12, "The key for the payment tests"),
        entry("Fern", "approval", 20, "Delete 38 old builds?"),
        entry("Quill", "plan", 41, "Split the editor"),
        entry("Lantern", "ready", 55, "Merge #212"),
        entry("Falcon", "loose", 70, "Try the installer", 0, "Release 3.2"),
      ].filter(({ id }) => !answered.has(id)),
      held: [],
      coordinators: { total: coordinators.length, working: work.length },
      pulls: null,
      issues: null,
      mergedLastHour: null,
      generatedAt: Date.now(),
    }),
    answerQueue: ({ entryId, action, holdSeconds }) => {
      hear({ queue: { entryId, action } });
      answered.add(entryId);
      const sendsAt = Date.now() + holdSeconds * 1000;
      return { ok: true, answerId: entryId, sendsAt };
    },
    undoAnswer: ({ answerId }) => ({ ok: answered.delete(answerId) }),
    listCoordinators: () => ({
      coordinators: coordinators.map(
        ({ id, name, project, headline, metrics, mttr }) => ({
          threadId: id,
          projectIds: [projectID(project)],
          headline,
          openQuestions: 0,
          openThreads: work.filter(([of, title]) => of === name && title)
            .length,
          metrics: {
            prOpen: metrics[0],
            prDraft: metrics[1],
            prFailing: metrics[2],
            issuesOpen: metrics[3],
            closedPerDay: 1,
            drainDays: null,
            mttr,
          },
        }),
      ),
    }),
  },
};

export const saidInCrowd = (id) =>
  news.find(
    ([name, title]) =>
      (title ? threadID(title) : coordinatorOf(name).id) === id,
  )?.[3] ?? pinned.find(({ title }) => threadID(title) === id)?.said;

const doneInCrowd = (id) =>
  work.find(
    ([name, title]) =>
      (title ? threadID(title) : coordinatorOf(name).id) === id,
  )?.[3];

const row = (id, rest) => ({
  id: rest.callId,
  threadId: id,
  turnId: null,
  sourceSeqStart: 1,
  sourceSeqEnd: 1,
  startedAt: Date.now(),
  createdAt: Date.now(),
  kind: "work",
  completedAt: null,
  approvalStatus: null,
  activityIntents: [],
  ...rest,
});

export function stepInCrowd(id, segments) {
  const picture = segments > 1 ? picturesInCrowd[id] : undefined;
  const step = doneInCrowd(id) ?? (hasRows(id) || picture ? {} : null);
  if (!step) return null;
  const view = row(id, {
    workKind: "image-view",
    status: "completed",
    callId: "call-view",
    path: `/demo/pictures/${picture}.png`,
  });
  const command = row(id, {
    workKind: "command",
    status: "pending",
    callId: "call-step",
    command: "make",
    output: "",
    description: step.command,
  });
  return {
    rows: [...(picture ? [view] : []), ...(step.command ? [command] : [])],
    activeThinking: null,
    pendingTodos: step.todo
      ? {
          sourceSeq: 1,
          updatedAt: 1,
          items: [{ id: "1", text: step.todo, status: "in_progress" }],
        }
      : null,
    activeWorkflows: [],
    activeBackgroundCommands: [],
    ...workOf(id),
  };
}
