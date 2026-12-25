import type { PromptInput, PromptTextMention } from "@bb/domain";
import type {
  TimelineRow,
  TimelineUserConversationRow,
} from "@bb/server-contract";

type TextInput = Extract<PromptInput, { type: "text" }>;

export function keptMentions(
  part: Pick<TextInput, "text" | "mentions">,
  start: number,
  text: string,
): PromptTextMention[] {
  let from = start;
  return part.mentions.flatMap((mention) => {
    const name = part.text.slice(mention.start, mention.end);
    const at = name === "" ? -1 : text.indexOf(name, from);
    if (at < 0) return [];
    from = at + name.length;
    return [{ ...mention, start: at, end: from }];
  });
}

function attachmentsOf({
  attachments,
}: TimelineUserConversationRow): PromptInput[] {
  if (attachments === null) return [];
  return [
    ...attachments.localImagePaths.map((path): PromptInput => ({
      type: "localImage",
      path,
    })),
    ...attachments.localFilePaths.map((path): PromptInput => {
      const detail = attachments.localFileDetails.find(
        (file) => file.path === path,
      );
      return {
        type: "localFile",
        path,
        ...(detail === undefined ? {} : { name: detail.name }),
        ...(detail?.sizeBytes == null ? {} : { sizeBytes: detail.sizeBytes }),
      };
    }),
  ];
}

export function editSent(
  rows: readonly TimelineRow[],
  id: string,
  text: string,
  operationId: string,
): string | null {
  const row = rows.find((candidate) => candidate.id === id);
  if (row?.kind !== "conversation" || row.role !== "user") return null;
  const mentions = keptMentions(
    { text: row.text, mentions: [...row.mentions] },
    0,
    text,
  );
  const written: PromptInput[] =
    text.trim() === "" ? [] : [{ type: "text", text, mentions }];
  return JSON.stringify({
    operationId,
    expectedRequestSequence: row.sourceSeqStart,
    input: [...written, ...attachmentsOf(row)],
  });
}
