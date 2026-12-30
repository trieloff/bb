import type { DisplayLook } from "../display.js";
import { type Shell, subcommand } from "../shell.js";
import { records } from "./records.js";

type Results = Extract<DisplayLook, { kind: "results" }>;
type Outcome = "passed" | "failed" | "running" | "skipped";

const MOST_FAILURES = 6;
const OUTCOMES: Record<string, Outcome> = {
  success: "passed",
  pass: "passed",
  fail: "failed",
  error: "failed",
  cancel: "failed",
  skipping: "skipped",
  failure: "failed",
  timed_out: "failed",
  startup_failure: "failed",
  cancelled: "failed",
  in_progress: "running",
  queued: "running",
  waiting: "running",
  pending: "running",
  requested: "running",
  skipped: "skipped",
  neutral: "skipped",
};
const MARKS: Record<string, Outcome> = {
  "✓": "passed",
  X: "failed",
  "*": "running",
  "-": "skipped",
};
const JOB =
  /^\s*(?<mark>[✓X*-]) (?<name>.+?)(?: in (?:\d+[hms])+)? \(ID \d+\)$/u;

interface Run {
  name: string | null;
  outcome: Outcome;
}

function outcomeOf(words: readonly string[]): Outcome | null {
  const known = words.flatMap((word) => OUTCOMES[word.toLowerCase()] ?? []);
  return known.find((outcome) => outcome !== "running") ?? known[0] ?? null;
}

function runIn(line: string): Run | null {
  const job = JOB.exec(line)?.groups;
  if (job !== undefined) {
    const outcome = MARKS[job.mark ?? ""];
    return outcome === undefined ? null : { name: job.name ?? null, outcome };
  }
  const hasTabs = line.includes("\t");
  const cells = line
    .split(hasTabs ? "\t" : /[\s|/]+/u)
    .map((cell) => cell.trim());
  const outcome = cells.length < 2 ? null : outcomeOf(cells);
  if (outcome === null) return null;
  const place = cells.findIndex((cell) => cell.toLowerCase() in OUTCOMES);
  const name = hasTabs
    ? cells.find(
        (cell) =>
          /\p{L}/u.test(cell) &&
          !/^(?:completed|[0-9a-f]{7,40}|\d{4}-\d\d-\d\dT\S+)$/u.test(cell) &&
          !(cell.toLowerCase() in OUTCOMES),
      )
    : cells
        .slice(0, place)
        .filter((cell) => !/^(?:\d+|completed)$/u.test(cell))
        .join(" ");
  return { name: name || null, outcome };
}

const NARROWS = /^(?:grep|egrep|rg|head|tail|wc|sort|uniq)$/u;
const MOST_WORDS = 8;

function runsIn(output: string, isAlone: boolean): Run[] {
  const known = records(output).flatMap((record): Run[] => {
    if (Array.isArray(record.jobs)) return [];
    const words = [
      record.conclusion,
      record.bucket,
      record.status,
      record.state,
    ].flatMap((value) => (typeof value === "string" ? value : []));
    const outcome = outcomeOf(words);
    const name = record.name ?? record.displayTitle ?? record.workflowName;
    return outcome === null
      ? []
      : [{ name: typeof name === "string" ? name : null, outcome }];
  });
  return known.length > 0
    ? known
    : output
        .split("\n")
        .filter(
          (line) =>
            JOB.test(line) ||
            line.includes("\t") ||
            (isAlone && line.trim().split(/\s+/u).length <= MOST_WORDS),
        )
        .flatMap((line) => runIn(line) ?? []);
}

export function ciRuns(
  shell: Shell,
  output: string,
  isAlone: boolean,
): Results | null {
  const isNarrowed = shell.pipelines.some(
    (pipeline) =>
      pipeline.some(
        ([name, ...words]) => name === "gh" && words.includes("checks"),
      ) && pipeline.some(([name = ""]) => NARROWS.test(name)),
  );
  if (isNarrowed) return null;
  const verbs = shell.pipelines.flat().flatMap(([name, ...words]) => {
    if (name !== "gh" || words.some((word) => word.startsWith("--log"))) {
      return [];
    }
    const [group, verb = ""] = subcommand(words);
    const isKnown =
      (group === "run" && /^(?:view|list|watch)$/u.test(verb)) ||
      (group === "pr" && verb === "checks");
    return isKnown ? [verb] : [];
  });
  if (verbs.length === 0) return null;
  const runs = runsIn(output, isAlone);
  if (runs.length === 0) return null;
  const count = (outcome: Outcome) =>
    runs.filter((run) => run.outcome === outcome).length;
  const failures = runs.flatMap(({ name, outcome }) =>
    outcome === "failed" && name !== null ? [name] : [],
  );
  return {
    kind: "results",
    of: verbs.every((verb) => verb === "list") ? "runs" : "checks",
    passed: count("passed"),
    failed: count("failed"),
    running: count("running"),
    skipped: count("skipped"),
    failures: [...new Set(failures)].slice(0, MOST_FAILURES),
  };
}
