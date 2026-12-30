#!/usr/bin/env node
import { execFile } from "node:child_process";
import { appendFileSync } from "node:fs";
import { setTimeout as sleep } from "node:timers/promises";
import { promisify } from "node:util";

const MAC = "xcode-27";
const WAITING = ["queued", "in_progress", "pending"];
const BEGUN = ["in_progress", "completed"];
const TRIES = 30;
const PAUSE = 10_000;

export function canStepAside(run, jobs) {
  const macs = jobs.filter(({ labels }) => labels.includes(MAC));
  const needsNone = jobs.some(({ conclusion }) => conclusion === "skipped");
  return (
    run.event === "pull_request" &&
    (macs.length > 0 || !needsNone) &&
    !macs.some(({ status }) => BEGUN.includes(status))
  );
}

export const comesBack = (run, heads) =>
  run.conclusion === "cancelled" && heads.includes(run.head_sha);

async function underWay(workflow, event, api) {
  const runs = new Map();
  for (const status of WAITING) {
    const query = `event=${event}&status=${status}&per_page=100`;
    const found = await api(`actions/workflows/${workflow}/runs?${query}`);
    for (const run of found.workflow_runs) runs.set(run.id, run);
  }
  return [...runs.values()];
}

export async function endTheNight(api) {
  try {
    for (const run of await underWay("fork-nightly.yml", "schedule", api)) {
      await api(`actions/runs/${run.id}/cancel`, "POST");
      console.log(`Ended until the next night: ${run.html_url}`);
    }
  } catch (error) {
    console.log(`::warning::The nightly run stays: ${error.message}`);
  }
}

export async function stepAside(api, note) {
  const aside = [];
  for (const run of await underWay("fork-ci.yml", "pull_request", api)) {
    try {
      const { jobs } = await api(`actions/runs/${run.id}/jobs?per_page=100`);
      if (!canStepAside(run, jobs)) continue;
      await api(`actions/runs/${run.id}/cancel`, "POST");
      aside.push(run.id);
      note(aside);
      console.log(`Stepped aside: ${run.head_branch}, ${run.html_url}`);
    } catch (error) {
      console.log(`::warning::Run ${run.id} stays: ${error.message}`);
    }
  }
  return aside;
}

export async function bringBack(ids, api, pause = () => sleep(PAUSE)) {
  const lost = [];
  for (const id of ids) {
    try {
      let run = await api(`actions/runs/${id}`);
      for (let n = 0; run.status !== "completed" && n < TRIES; n += 1) {
        await pause();
        run = await api(`actions/runs/${id}`);
      }
      if (run.status !== "completed") throw new Error("it doesn't end");
      const open = await api("pulls?state=open&per_page=100");
      if (
        !comesBack(
          run,
          open.map(({ head }) => head.sha),
        )
      ) {
        console.log(`Not needed any more: ${run.head_branch}`);
        continue;
      }
      await api(`actions/runs/${id}/rerun-failed-jobs`, "POST");
      console.log(`Started again: ${run.head_branch}, ${run.html_url}`);
    } catch (error) {
      lost.push(id);
      console.log(`::error::Start run ${id} again by hand: ${error.message}`);
    }
  }
  return lost;
}

export async function github(path, method = "GET") {
  const place = `repos/${process.env.GITHUB_REPOSITORY}/${path}`;
  const { stdout } = await promisify(execFile)(
    "gh",
    ["api", "--method", method, place],
    { maxBuffer: 64 * 1024 * 1024 },
  );
  return stdout.trim() ? JSON.parse(stdout) : null;
}

if (import.meta.main) {
  if (process.argv[2] === "back") {
    const lost = await bringBack(JSON.parse(process.env.ASIDE), github);
    if (lost.length > 0) process.exitCode = 1;
  } else {
    await endTheNight(github);
    await stepAside(github, (ids) =>
      appendFileSync(
        process.env.GITHUB_OUTPUT,
        `aside=${JSON.stringify(ids)}\n`,
      ),
    );
  }
}
