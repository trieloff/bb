import assert from "node:assert/strict";
import { test } from "node:test";
import { bringBack, canStepAside, endTheNight, stepAside } from "./aside.mjs";

const mac = (status) => ({ status, labels: ["xcode-27"] });
const linux = { status: "completed", labels: ["ubuntu-latest"] };
const run = (id, more) => ({
  id,
  event: "pull_request",
  status: "completed",
  conclusion: "cancelled",
  head_sha: `sha-${id}`,
  head_branch: `shop-${id}`,
  html_url: `https://example.com/${id}`,
  ...more,
});

function server({ runs, jobs = {}, open = [], refused = [] }) {
  const sent = [];
  const api = async (path, method = "GET") => {
    if (method === "POST") {
      if (refused.includes(path)) throw new Error("refused");
      sent.push(path);
      return null;
    }
    if (path.startsWith("pulls")) return open.map((sha) => ({ head: { sha } }));
    if (path.startsWith("actions/workflows")) return { workflow_runs: runs };
    const [, id, isAboutJobs] = /runs\/(\d+)(\/jobs)?/u.exec(path);
    return isAboutJobs
      ? { jobs: jobs[id] }
      : runs.find((one) => one.id === Number(id));
  };
  return { api, sent };
}

test("only a pull request none of whose Macs has begun steps aside", () => {
  const pull = { event: "pull_request" };
  assert.ok(canStepAside(pull, [linux, mac("queued"), mac("queued")]));
  assert.ok(!canStepAside(pull, [mac("queued"), mac("in_progress")]));
  assert.ok(!canStepAside(pull, [mac("queued"), mac("completed")]));
  assert.ok(canStepAside(pull, [linux]), "its Macs aren't listed yet");
  const none = { status: "completed", conclusion: "skipped", labels: [] };
  assert.ok(!canStepAside(pull, [linux, none]));
  assert.ok(!canStepAside({ event: "push" }, [mac("queued")]));
});

test("notes each run it cancelled, and goes on after one it can't", async () => {
  const { api, sent } = server({
    runs: [run(1), run(2), run(3), run(4)],
    jobs: {
      1: [mac("queued")],
      2: [mac("in_progress")],
      3: [mac("queued")],
      4: [mac("queued")],
    },
    refused: ["actions/runs/3/cancel"],
  });
  const notes = [];
  await stepAside(api, (ids) => notes.push([...ids]));
  assert.deepEqual(sent, ["actions/runs/1/cancel", "actions/runs/4/cancel"]);
  assert.deepEqual(notes, [[1], [1, 4]]);
});

test("ends the nightly run, but none that someone began by hand", async () => {
  const asked = [];
  const { api, sent } = server({ runs: [run(1)] });
  await endTheNight((path, method) => {
    if (method !== "POST") asked.push(path);
    return api(path, method);
  });
  assert.deepEqual(sent, ["actions/runs/1/cancel"]);
  assert.ok(
    asked.every((path) => /fork-nightly\.yml.*event=schedule/u.test(path)),
  );
});

test("lets the upload go on if the nightly run can't be ended", async () => {
  const refused = ["actions/runs/1/cancel"];
  const { api, sent } = server({ runs: [run(1)], refused });
  await endTheNight(api);
  assert.deepEqual(sent, []);
});

test("starts those again that are still what's to be checked", async () => {
  const { api, sent } = server({
    runs: [run(1), run(2), run(3, { conclusion: "success" }), run(4), run(5)],
    open: ["sha-1", "sha-3", "sha-4"],
    refused: ["actions/runs/4/rerun-failed-jobs"],
  });
  assert.deepEqual(await bringBack([1, 2, 3, 4], api), [4]);
  assert.deepEqual(sent, ["actions/runs/1/rerun-failed-jobs"]);
});

test("waits until a cancelled run has ended", async () => {
  const one = run(1, { status: "in_progress", conclusion: null });
  const { api, sent } = server({ runs: [one], open: ["sha-1"] });
  const end = () => Object.assign(one, run(1));
  assert.deepEqual(await bringBack([1], api, end), []);
  assert.equal(sent.length, 1);
});
