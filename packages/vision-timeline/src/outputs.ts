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

function startsIn(rows: readonly TimelineRow[]): TimelineCommandWorkRow[] {
  return rows.flatMap((row) =>
    row.kind === "work" && row.workKind === "command"
      ? PLACE.test(row.output)
        ? [row]
        : []
      : startsIn(insideOf(row)),
  );
}

export class JobStarts {
  #known = new Map<string, JobStart>();

  find(
    jobs: readonly TimelineWorkflowWorkRow[],
    rows: readonly TimelineRow[],
  ): ReadonlyMap<string, JobStart> {
    const ids = new Set(jobs.map(({ id }) => id));
    for (const id of this.#known.keys()) {
      if (!ids.has(id)) this.#known.delete(id);
    }
    if (jobs.every(({ id }) => this.#known.has(id))) return this.#known;
    const commands = startsIn(rows);
    const around = (job: TimelineWorkflowWorkRow) =>
      commands.filter(
        ({ sourceSeqStart, sourceSeqEnd }) =>
          sourceSeqStart <= job.sourceSeqStart &&
          job.sourceSeqStart <= sourceSeqEnd,
      );
    const found = jobs.map((job) => ({ job, commands: around(job) }));
    for (const { job, commands: own } of found) {
      const [command, ...others] = own;
      const isShared = found.some(
        (other) =>
          other.job !== job &&
          command !== undefined &&
          other.commands.includes(command),
      );
      if (command === undefined || others.length > 0 || isShared) continue;
      const outputPath = PLACE.exec(command.output)?.[1];
      if (outputPath === undefined) continue;
      this.#known.set(job.id, { command: command.command, outputPath });
    }
    return this.#known;
  }
}
