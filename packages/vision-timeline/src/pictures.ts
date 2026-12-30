import type { ThreadTimelineResponse, TimelineRow } from "@bb/server-contract";
import { displayAttachments } from "./messages.js";
import { displayPicture, isCall, isMoving } from "./runs.js";
import { isSentPicture, sentPictures } from "./sent.js";

const MOST = 4;
const IN_TEXT = /!\[[^\]]*\]\(\s*<?(\/[^)>\s]+)>?[^)]*\)/gu;

function picturesOf(row: TimelineRow, sent: readonly string[]): string[] {
  if (row.kind === "turn") {
    return (row.children ?? []).flatMap((child) => picturesOf(child, sent));
  }
  if (isSentPicture(row, sent)) return [];
  if (row.kind === "conversation") {
    const written =
      row.role === "assistant"
        ? [...row.text.matchAll(IN_TEXT)].flatMap(([, path]) => path ?? [])
        : [];
    return [...displayAttachments(row.attachments).images, ...written];
  }
  return isCall(row) ? [displayPicture(row)?.path ?? []].flat() : [];
}

export function describePictures(json: string, most = MOST): string {
  const { rows } = JSON.parse(json) as ThreadTimelineResponse;
  const sent = sentPictures(rows);
  const own = rows
    .flatMap((row) => picturesOf(row, sent))
    .filter((source) => !/^https?:/iu.test(source) && !isMoving(source))
    .reverse();
  return JSON.stringify([...new Set(own)].slice(0, most));
}
