import assert from "node:assert/strict";
import { test } from "node:test";
import { startAgain } from "./again.mjs";

const lost = { id: 7, name: "iPhone", conclusion: "cancelled", runner_id: 0 };
const failed = { id: 8, name: "Mac", conclusion: "failure", runner_id: 3 };
const WHY = "The job was not acquired by Runner of type hosted";

function server({ run, attempts, note = WHY, latest = 1, open = ["sha"] }) {
  const sent = [];
  const known = {
    ...{ id: 1, run_attempt: attempts.length, event: "pull_request" },
    ...{ head_branch: "fix/shop", head_sha: "sha", workflow_id: 5, ...run },
  };
  const api = async (path, method = "GET") => {
    if (method === "POST") return sent.push(path);
    const [, attempt] = /attempts\/(\d+)/u.exec(path) ?? [];
    if (attempt) return { jobs: attempts[attempt - 1] };
    if (path.startsWith("check-runs")) return [{ message: note }];
    if (path.startsWith("pulls")) return open.map((sha) => ({ head: { sha } }));
    if (path.startsWith("actions/workflows"))
      return { workflow_runs: [{ id: latest }] };
    return known;
  };
  return { api, sent };
}

const startsAgain = async (settings) => {
  const { api, sent } = server(settings);
  await startAgain(1, api);
  return sent.length > 0;
};

test("starts a run again that got no Mac, once", async () => {
  const { api, sent } = server({ attempts: [[lost, failed]] });
  assert.match(await startAgain(1, api), /no Mac for iPhone\./u);
  assert.deepEqual(sent, ["actions/runs/1/rerun-failed-jobs"]);
  assert.ok(!(await startsAgain({ attempts: [[lost], [lost]] })));
  assert.ok(await startsAgain({ attempts: [[failed], [lost]] }));
});

test("leaves alone what failed or was cancelled by someone", async () => {
  assert.ok(!(await startsAgain({ attempts: [[failed]] })));
  const note = "Canceling since a higher priority request exists";
  assert.ok(!(await startsAgain({ attempts: [[lost]], note })));
});

test("leaves alone what nobody waits for", async () => {
  const attempts = [[lost]];
  assert.ok(!(await startsAgain({ attempts, latest: 2 })));
  assert.ok(!(await startsAgain({ attempts, open: [] })));
  const run = { event: "push" };
  assert.ok(await startsAgain({ attempts, run, open: [] }));
});
