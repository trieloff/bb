import { GONE, PUT_AWAY } from "./stand-in-looks.mjs";
import { hear } from "./stand-in-pending.mjs";

const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;
const DEMO = { id: "proj_demo00000001", name: "Demo" };
const TOGGLE = "thr_demo00000002";
const WEBSHOP = "thr_coordinator_0";
const ZONE = "Europe/Berlin";

const every = (cron) => ({ triggerType: "schedule", cron, timezone: ZONE });

const begin = () => {
  const now = Date.now();
  const agent = (prompt, targetThreadId) => ({
    mode: "agent",
    prompt,
    targetThreadId,
  });
  const script = {
    mode: "script",
    scriptFile: "tidy.sh",
    script: "#!/bin/sh\nfind .cache -mtime +7 -delete\n",
  };
  const done = (hours) => ({
    lastRunAt: now - hours * HOUR,
    lastRunStatus: "succeeded",
    runCount: 9,
  });
  const failed = (hours, lastError) => ({
    ...done(hours),
    lastRunStatus: "failed",
    lastError,
  });
  const ahead = (hours) => ({ nextRunAt: now + hours * HOUR });
  const paused = (days) => ({
    enabled: false,
    nextRunAt: null,
    updatedAt: now - days * DAY,
  });
  return [
    {
      id: "auto_next0",
      name: "Nightly look",
      trigger: every("30 4 * * *"),
      execution: agent("See whether the nightly run is green.", TOGGLE),
      ...ahead(3),
      ...done(21),
    },
    {
      id: "auto_next1",
      name: "Measure again",
      trigger: { triggerType: "once", runAt: now + 4 * HOUR },
      execution: agent("Measure the dashboard once more.", PUT_AWAY),
      ...ahead(4),
    },
    {
      id: "auto_next2",
      name: "Water the plants",
      trigger: every("0 */5 * * *"),
      execution: agent("Water them.", GONE),
      ...ahead(5),
      ...done(1),
    },
    {
      id: "auto_next3",
      name: "Collect the numbers",
      trigger: every("0 9 * * 1"),
      execution: agent("Collect last week's numbers."),
      ...ahead(26),
      ...done(142),
    },
    {
      id: "auto_next4",
      name: "Tidy the caches",
      trigger: every("*/10 * * * *"),
      execution: script,
      ...ahead(1),
      ...done(0.1),
      lastRunStatus: "skipped",
    },
    {
      id: "auto_triage",
      name: "Triage the open issues",
      trigger: every("15 8 * * 1-5"),
      execution: agent(
        "Look at the issues that came in since yesterday. Give each a label, close what's been done, and start a worker for whatever is small.",
        WEBSHOP,
      ),
      ...paused(2),
      ...done(50),
    },
    {
      id: "auto_links",
      name: "Look for broken links",
      trigger: every("7,37 * * * *"),
      execution: script,
      ...paused(1),
      ...failed(25, "Script exited with code 1: 3 links lead nowhere"),
    },
    {
      id: "auto_release",
      name: "Watch the release",
      trigger: every("*/5 * * * *"),
      execution: script,
      ...paused(30),
      ...done(720),
    },
    {
      id: "auto_demo1",
      name: "Nightly look",
      trigger: every("0 2 * * *"),
      execution: agent("Read the newest notes.", TOGGLE),
      projectId: "proj_demo00000002",
      ...paused(3),
      ...done(70),
    },
  ].map((one) => ({
    projectId: DEMO.id,
    enabled: true,
    origin: "agent",
    createdByThreadId: null,
    lastRunAt: null,
    runCount: 0,
    lastRunStatus: null,
    lastRunThreadId: null,
    lastError: null,
    createdAt: now - 40 * DAY,
    updatedAt: now - HOUR,
    ...one,
  }));
};

let automations = begin();
let manual = [];

export const restoreAutomations = () => {
  automations = begin();
  manual = [];
};

const find = (id) => automations.find((one) => one.id === id);

const change = (id, fields) => {
  automations = automations.map((one) =>
    one.id === id ? { ...one, ...fields, updatedAt: Date.now() } : one,
  );
  return find(id);
};

const isHeard = (deed, { automationId, ...input }) =>
  hear({ automation: automationId, deed, ...input });

export const automationAnswers = {
  automations_overview: () => ({
    automations: automations
      .filter(({ projectId }) => projectId === DEMO.id)
      .map((automation) => ({ automation, project: DEMO })),
  }),
  automations_list: ({ projectId, targetThreadId }) =>
    automations.filter((one) =>
      projectId === undefined
        ? one.execution.targetThreadId === targetThreadId &&
          !one.id.startsWith("auto_next")
        : one.projectId === projectId,
    ),
  automations_get: ({ automationId }) => find(automationId),
  automations_runs: ({ automationId }) => {
    const { runCount, lastRunAt, lastRunStatus, lastError, execution } =
      find(automationId);
    const past = [0, 1, 2].slice(0, runCount).map((index) => ({
      id: `run_${automationId}_${index}`,
      automationId,
      threadId: execution.targetThreadId ?? null,
      status: index === 0 ? lastRunStatus : "succeeded",
      skipReason: null,
      error: index === 0 ? lastError : null,
      startedAt: lastRunAt - index * DAY,
      finishedAt: lastRunAt - index * DAY + 40_000,
    }));
    const own = manual.filter((run) => run.automationId === automationId);
    return { runs: [...own, ...past], nextCursor: null };
  },
  automations_pause: (input) => {
    isHeard("pause", input);
    return change(input.automationId, { enabled: false, nextRunAt: null });
  },
  automations_resume: (input) => {
    isHeard("resume", input);
    return change(input.automationId, {
      enabled: true,
      nextRunAt: Date.now() + 2 * HOUR,
      lastError: null,
    });
  },
  automations_run: (input) => {
    isHeard("run", input);
    const run = {
      id: `run_manual_${manual.length}`,
      automationId: input.automationId,
      threadId: find(input.automationId).execution.targetThreadId ?? null,
      status: "running",
      skipReason: null,
      error: null,
      startedAt: Date.now(),
      finishedAt: null,
    };
    manual.unshift(run);
    return { run };
  },
  automations_update: (input) => {
    isHeard("update", input);
    const { automationId, name, trigger, agent } = input;
    const { execution, ...one } = find(automationId);
    return change(automationId, {
      name: name ?? one.name,
      trigger: trigger ?? one.trigger,
      execution: { ...execution, ...agent },
    });
  },
  automations_delete: (input) => {
    isHeard("delete", input);
    automations = automations.filter(({ id }) => id !== input.automationId);
    return { ok: true };
  },
};
