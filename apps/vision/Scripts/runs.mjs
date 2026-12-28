import { readdirSync, rmSync } from "node:fs";
import path from "node:path";
import { livingOf, readNote, thisProcess, writeWhole } from "./queue.mjs";

const NOTE = "run.json";
const KEPT = 10;

export async function clearOldRuns(runs) {
  const all = readdirSync(runs)
    .sort()
    .reverse()
    .map((name) => path.join(runs, name))
    .map((folder) => ({ folder, ...readNote(path.join(folder, NOTE)) }));
  const living = await livingOf(all.filter(({ pid }) => pid));
  const ended = all.filter((run) => !living.includes(run));
  const useful = ended.filter(({ folder }) =>
    readdirSync(folder).some((name) => name !== NOTE),
  );
  const kept = useful.slice(0, KEPT);
  for (const run of ended.filter((old) => !kept.includes(old)))
    rmSync(run.folder, { recursive: true, force: true });
}

export async function noteRun(run) {
  writeWhole(path.join(run, NOTE), await thisProcess());
  await clearOldRuns(path.dirname(run));
}
