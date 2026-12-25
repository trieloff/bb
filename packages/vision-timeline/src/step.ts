import type { ThreadTimelineResponse } from "@bb/server-contract";
import {
  buildTimelineRowTitle,
  buildTimelineViewRows,
  createTimelineViewRowsCache,
  extractThinkingStatusLine,
  type ThreadTimelineViewRow,
} from "@bb/thread-view";

const LONGEST = 240;

function latestStep(rows: readonly ThreadTimelineViewRow[]): string | null {
  const row = rows
    .flatMap((candidate) =>
      candidate.kind === "conversation" ? [] : [candidate],
    )
    .at(-1);
  if (row === undefined) return null;
  const inside = row.kind === "turn" ? latestStep(row.children ?? []) : null;
  return (
    inside ??
    buildTimelineRowTitle(row, {
      summaryStyle: "bundle",
      workStyle: "default",
      isActiveLatestBundle: true,
    }).plain
  );
}

export function describeStep(json: string): string | null {
  const latest = JSON.parse(json) as ThreadTimelineResponse;
  const todo = latest.pendingTodos?.items.find(
    ({ status }) => status === "in_progress",
  );
  const thinking = extractThinkingStatusLine(latest.activeThinking?.text);
  const step =
    todo?.text ??
    thinking ??
    latestStep(
      buildTimelineViewRows(latest.rows, {
        cache: createTimelineViewRowsCache(),
        rollUpOpenStep: false,
      }),
    );
  return step?.replace(/\s+/gu, " ").trim().slice(0, LONGEST) || null;
}
