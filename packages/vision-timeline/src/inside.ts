import type { TimelineRow } from "@bb/server-contract";

export function insideOf(row: TimelineRow): readonly TimelineRow[] {
  if (row.kind === "turn") return row.children ?? [];
  const isDelegation = row.kind === "work" && row.workKind === "delegation";
  return isDelegation ? (row.childRows ?? []) : [];
}
