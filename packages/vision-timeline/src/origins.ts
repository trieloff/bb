import type { TimelineRow } from "@bb/server-contract";
import type { DisplayNotice } from "./display.js";

interface RequestEvent {
  seq: number;
  data: { originPluginId?: string | null };
}

type Reading = Pick<DisplayNotice, "beside" | "sort" | "text"> & {
  name: string;
};

const PAGE = 100;
const SPEAKS_FOR_THE_PERSON =
  /^(?:a2ui|ask-user-question|audio|bulk-reply|decisions|drafts|gtd-sidebar|provider-.+|scheduled-send|secrets|side-chat|unfurl)$/u;
const HAPPENED =
  /^GitHub (\w+) on (https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/pull\/(\d+))$/u;
const HAPPENINGS: Record<string, string> = {
  check_run: "Checks ran on",
  check_suite: "Checks ran on",
  issue_comment: "Comment on",
  pull_request_review: "Review of",
  pull_request_review_comment: "Review of",
};

function nameOf(plugin: string): string {
  const words = plugin.replace(/^bb--/u, "").replaceAll("-", " ");
  return words.slice(0, 1).toUpperCase() + words.slice(1);
}

export function readPlugin(text: string, plugin: string): Reading | null {
  const [, event = "", url = "", repository = "", number = ""] =
    HAPPENED.exec(text.trim()) ?? [];
  if (url !== "") {
    const what = HAPPENINGS[event];
    return {
      sort: "pull",
      name: what === undefined ? `#${number} changed` : `${what} #${number}`,
      text: `[${repository}#${number}](${url})`,
      beside: "",
    };
  }
  return SPEAKS_FOR_THE_PERSON.test(plugin)
    ? null
    : { sort: "automation", name: nameOf(plugin), text, beside: null };
}

export function typedRows(rows: readonly TimelineRow[]): number[] {
  return rows.flatMap((row) => {
    if (row.kind === "turn") return typedRows(row.children ?? []);
    return row.kind === "conversation" &&
      row.role === "user" &&
      row.initiator === "user"
      ? [row.messageSeq]
      : [];
  });
}

export class Origins {
  #plugins = new Map<number, string | null>();

  of(seq: number): string | null {
    return this.#plugins.get(seq) ?? null;
  }

  query(rows: readonly TimelineRow[]): string | null {
    const unknown = typedRows(rows).filter((seq) => !this.#plugins.has(seq));
    if (unknown.length === 0) return null;
    return JSON.stringify({
      types: "client/turn/requested",
      order: "asc",
      limit: String(PAGE),
      afterSeq: String(Math.max(0, Math.min(...unknown) - 1)),
      beforeSeq: String(Math.max(...unknown) + 1),
    });
  }

  add(rows: readonly TimelineRow[], json: string): void {
    const events = JSON.parse(json) as RequestEvent[];
    for (const { seq, data } of events) {
      this.#plugins.set(seq, data.originPluginId ?? null);
    }
    const last = events.at(-1)?.seq ?? 0;
    const end = events.length < PAGE ? Infinity : last;
    for (const seq of typedRows(rows)) {
      if (seq <= end && !this.#plugins.has(seq)) this.#plugins.set(seq, null);
    }
  }
}
