import {
  isBackgroundAgentTaskType,
  isBackgroundScriptTaskType,
} from "@bb/domain";
import type {
  ThreadTimelineResponse,
  TimelineCommandWorkRow,
  TimelineRow,
} from "@bb/server-contract";
import type { DisplayRequest } from "./display.js";

const PLACE = /Output is being written to: (\S.*?\.output)(?=[.\s]|$)/u;
const PREFIX = "job-start:";
const RETRY_DELAYS_MS = [2_000, 10_000, 60_000, 300_000];
const REACH = 40;

export interface JobStart {
  command: string;
  outputPath: string;
}

interface Search {
  seq: number;
  askedAt: number;
  state: "asking" | "running" | "failed" | "over";
  failures: number;
  start: JobStart | null;
}

function commandsIn(rows: readonly TimelineRow[]): TimelineCommandWorkRow[] {
  return rows.flatMap((row) => {
    if (row.kind !== "work") return [];
    if (row.workKind === "delegation") return commandsIn(row.childRows ?? []);
    return row.workKind === "command" ? [row] : [];
  });
}

export class JobStarts {
  #searches = new Map<string, Search>();

  startOf(jobId: string): JobStart | null {
    return this.#searches.get(jobId)?.start ?? null;
  }

  requests({
    activeBackgroundCommands,
    maxSeq,
  }: ThreadTimelineResponse): DisplayRequest[] {
    const jobs = activeBackgroundCommands.filter(
      ({ taskType }) =>
        !isBackgroundAgentTaskType(taskType) &&
        !isBackgroundScriptTaskType(taskType),
    );
    const ids = new Set(jobs.map(({ id }) => id));
    for (const id of this.#searches.keys()) {
      if (!ids.has(id)) this.#searches.delete(id);
    }
    return jobs.flatMap(({ id, turnId, sourceSeqStart: seq }) => {
      const known = this.#searches.get(id);
      const isDue =
        known === undefined
          ? maxSeq > seq
          : known.state === "failed" ||
            (known.state === "running" && maxSeq > known.askedAt);
      if (turnId === null || !isDue) return [];
      const delayMs =
        known?.state === "failed"
          ? RETRY_DELAYS_MS[known.failures - 1]
          : undefined;
      this.#searches.set(id, {
        seq,
        askedAt: maxSeq,
        state: "asking",
        failures: known?.failures ?? 0,
        start: null,
      });
      const query = {
        turnId,
        sourceSeqStart: String(Math.max(1, seq - REACH)),
        sourceSeqEnd: String(seq + REACH),
      };
      return [
        {
          rowId: PREFIX + id,
          ...(delayMs === undefined ? {} : { delayMs }),
          query,
        },
      ];
    });
  }

  answer(rowId: string, rows: readonly TimelineRow[] | null): boolean {
    if (!rowId.startsWith(PREFIX)) return false;
    const search = this.#searches.get(rowId.slice(PREFIX.length));
    if (search === undefined) return true;
    if (rows === null) {
      search.failures += 1;
      search.state =
        search.failures <= RETRY_DELAYS_MS.length ? "failed" : "over";
      return true;
    }
    const around = commandsIn(rows).filter(
      ({ sourceSeqStart, sourceSeqEnd, status }) =>
        sourceSeqStart <= search.seq &&
        (status === "pending" || search.seq <= sourceSeqEnd),
    );
    if (around.some(({ status }) => status === "pending")) {
      search.state = "running";
      return true;
    }
    search.state = "over";
    const starts = around.flatMap(({ command, output }) => {
      const outputPath = PLACE.exec(output)?.[1];
      return outputPath === undefined ? [] : [{ command, outputPath }];
    });
    search.start = starts.length === 1 ? (starts[0] ?? null) : null;
    return true;
  }
}
