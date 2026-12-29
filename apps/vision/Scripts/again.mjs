#!/usr/bin/env node
import { github } from "./aside.mjs";

const NO_MAC = "not acquired by Runner";

async function lostIn(run, attempt, api) {
  const path = `actions/runs/${run.id}/attempts/${attempt}/jobs?per_page=100`;
  const { jobs } = await api(path);
  const without = jobs.filter(
    (job) => job.conclusion === "cancelled" && !job.runner_id,
  );
  const lost = [];
  for (const job of without) {
    const notes = await api(`check-runs/${job.id}/annotations`);
    if (notes.some(({ message }) => message?.includes(NO_MAC)))
      lost.push(job.name);
  }
  return lost;
}

async function isLatest(run, api) {
  const branch = encodeURIComponent(run.head_branch);
  const query = `branch=${branch}&event=${run.event}&per_page=1`;
  const path = `actions/workflows/${run.workflow_id}/runs?${query}`;
  const [latest] = (await api(path)).workflow_runs;
  if (latest?.id !== run.id) return false;
  if (run.event !== "pull_request") return true;
  const open = await api("pulls?state=open&per_page=100");
  return open.some(({ head }) => head.sha === run.head_sha);
}

export async function startAgain(id, api) {
  const run = await api(`actions/runs/${id}`);
  const lost = await lostIn(run, run.run_attempt, api);
  if (lost.length === 0) return "It didn't fail for want of a Mac.";
  for (let attempt = 1; attempt < run.run_attempt; attempt += 1)
    if ((await lostIn(run, attempt, api)).length > 0)
      return "It has started again once already.";
  if (!(await isLatest(run, api))) return "Nobody needs it any more.";
  await api(`actions/runs/${id}/rerun-failed-jobs`, "POST");
  return `Started again, as GitHub had no Mac for ${lost.join(", ")}.`;
}

if (import.meta.main) console.log(await startAgain(process.env.RUN, github));
