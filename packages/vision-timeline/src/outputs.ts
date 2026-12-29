import {
  isBackgroundAgentTaskType,
  isBackgroundScriptTaskType,
} from "@bb/domain";
import type {
  TimelineCommandWorkRow,
  TimelineRow,
  TimelineWorkflowWorkRow,
} from "@bb/server-contract";
import { insideOf } from "./inside.js";

const PLACE = /Output is being written to: (\S.*?\.output)(?=[.\s]|$)/u;

export interface JobStart {
  command: string;
  outputPath: string;
}

type Whole = (row: TimelineCommandWorkRow) => TimelineCommandWorkRow | null;

function commandsIn(rows: readonly TimelineRow[]): TimelineCommandWorkRow[] {
  return rows.flatMap((row) =>
    row.kind === "work" && row.workKind === "command"
      ? [row]
      : commandsIn(insideOf(row)),
  );
}

function mayHaveBegun(
  row: TimelineCommandWorkRow,
  { sourceSeqStart: seq }: TimelineWorkflowWorkRow,
): boolean {
  return (
    row.sourceSeqStart <= seq &&
    seq <= row.sourceSeqEnd &&
    (row.contentDeferred === true || PLACE.test(row.output))
  );
}

export class JobStarts {
  #known = new Map<string, JobStart>();

  find(
    active: readonly TimelineWorkflowWorkRow[],
    rows: readonly TimelineRow[],
    wholeOf: Whole,
  ): ReadonlyMap<string, JobStart> {
    const jobs = active.filter(
      ({ taskType }) =>
        !isBackgroundAgentTaskType(taskType) &&
        !isBackgroundScriptTaskType(taskType),
    );
    const ids = new Set(jobs.map(({ id }) => id));
    for (const id of this.#known.keys()) {
      if (!ids.has(id)) this.#known.delete(id);
    }
    if (jobs.every(({ id }) => this.#known.has(id))) return this.#known;
    const all = commandsIn(rows);
    const found = jobs.map((job) => {
      const near = all.filter((row) => mayHaveBegun(row, job));
      const whole = near.map((row) =>
        row.contentDeferred === true ? wholeOf(row) : row,
      );
      const commands = whole.filter(
        (row) => row === null || PLACE.test(row.output),
      );
      return { job, commands };
    });
    for (const { job, commands } of found) {
      const [command, ...others] = commands;
      if (!command || others.length > 0) continue;
      const isShared = found.some(
        (other) =>
          other.job !== job &&
          other.commands.some((row) => row?.id === command.id),
      );
      const outputPath = PLACE.exec(command.output)?.[1];
      if (isShared || outputPath === undefined) continue;
      this.#known.set(job.id, { command: command.command, outputPath });
    }
    return this.#known;
  }
}
