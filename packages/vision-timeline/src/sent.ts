import type { TimelineRow } from "@bb/server-contract";
import { displayAttachments } from "./messages.js";
import { displayPicture, isCall } from "./runs.js";

export function sentPictures(rows: readonly TimelineRow[]): string[] {
  return rows.flatMap((row) =>
    row.kind === "conversation" && row.role === "user"
      ? displayAttachments(row.attachments).images
      : [],
  );
}

export function isSentPicture(
  row: TimelineRow,
  sent: readonly string[],
): boolean {
  const path = isCall(row) ? displayPicture(row)?.path : undefined;
  if (path === undefined) return false;
  return sent.some((name) => path === name || path.endsWith(`/${name}`));
}
