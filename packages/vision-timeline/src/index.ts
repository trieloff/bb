import {
  appendPendingSteerRows,
  areTimelinePaginationCursorsEqual,
  buildLoadedTimelineState,
  collectTimelineAutoExpansionRowIds,
  deferredTimelineContentItemId,
  isRunningThreadRuntimeDisplayStatus,
  mergeLoadedTimelineWithLatest,
  prependLoadedTimelinePage,
  recoverLoadedTimelineAfterStaleCursor,
  releaseLoadedRowsAboveLatestWindow,
  resolveDeferredTimelineContent,
  resolveLoadedTimelineSurfaceKey,
  type LoadedTimelineState,
} from "@bb/client-core";
import type {
  ActiveTurnDisplay,
  ChangedMessage,
  ThreadChangeKind,
  ThreadRuntimeDisplayStatus,
} from "@bb/domain";
import {
  applyThreadTimelineDelta,
  isThreadTimelineDelta,
  type ThreadTimelineReadResponse,
  type ThreadTimelineResponse,
  type ThreadTimelineSignal,
  type TimelineRow,
  type TimelineTurnSummaryDetailsResponse,
} from "@bb/server-contract";
import {
  activityIntentTitleGlyph,
  buildTimelineActivityIntentTitles,
  buildTimelineRowTitle,
  buildTimelineViewRows,
  createTimelineViewRowsCache,
  endsInRollUpStep,
  extractThinkingStatusLine,
  findActiveLatestBundleId,
  parseSentThreadMessage,
  trailingRollUpReasoningRow,
  type ThreadTimelineViewRow,
} from "@bb/thread-view";
import {
  displayBodies,
  displayGlyph,
  displayTint,
  displayTitle,
  isExpandable,
  isQuiet,
  type OutputState,
} from "./activity.js";
import type {
  DisplayActivity,
  DisplayLoad,
  DisplayRequest,
  DisplayRow,
  DisplayUpdate,
  DisplayWork,
  DisplayWorking,
} from "./display.js";
import { editSent } from "./edits.js";
import { gatherMail } from "./mail.js";
import { displayMessage, sentMessage } from "./messages.js";
import { describeWork } from "./work.js";

export interface ThreadState {
  id: string;
  status: string;
  displayStatus: ThreadRuntimeDisplayStatus;
  hasPendingInteraction: boolean;
  updatedAt: number;
  statusChangedAt?: number | null;
  lastReadAt: number | null;
  latestAttentionAt: number;
  activeTurnDisplay: ActiveTurnDisplay | null;
}

type ActivityRow = Exclude<ThreadTimelineViewRow, { kind: "conversation" }>;

interface Detail {
  query: string;
  rows: TimelineRow[];
  olderCursor: string | null;
  load: "loading" | "failed" | "loaded" | "loadingMore";
}

interface Source {
  turnId: string | null;
  sourceSeqStart: number;
  sourceSeqEnd: number;
}

interface Scope {
  isActive: boolean;
  isBundle: boolean;
  source: Source | null;
}

const TOP: Omit<Scope, "isActive"> = { isBundle: false, source: null };
const MOST_KEPT_OPEN = 24;
const REWRITES: readonly ThreadChangeKind[] = [
  "history-rewritten",
  "history-compacted",
];
const STATE_CHANGES: readonly ThreadChangeKind[] = [
  "interactions-changed",
  "queue-changed",
  "read-state-changed",
  "status-changed",
];

class Timeline {
  #latest: ThreadTimelineResponse | null = null;
  #loaded: LoadedTimelineState | null = null;
  #thread: ThreadState | null = null;
  #cutoff: { attentionAt: number; at: number | null } | null = null;
  #chosen = new Map<string, boolean>();
  #autoOpen = new Set<string>();
  #keptOpen = new Set<string>();
  #details = new Map<string, Detail>();
  #requests = new Map<string, DisplayRequest>();
  #cache = createTimelineViewRowsCache();
  #sent = new Map<string, string>();
  #order = "";
  #work = "[]";
  #context = "null";
  #streamingId: string | null = null;
  #thinking: { id: string; label: string } | null = null;

  hear(json: string): "applied" | "ignored" | "refetch" | "thread" {
    const message = JSON.parse(json) as ChangedMessage | ThreadTimelineSignal;
    if (message.type === "thread-timeline") {
      return message.target.threadId === this.#thread?.id
        ? this.#receive(message.timeline)
        : "ignored";
    }
    if (
      message.type !== "changed" ||
      message.entity !== "thread" ||
      message.id !== this.#thread?.id
    ) {
      return "ignored";
    }
    const includes = (kinds: readonly ThreadChangeKind[]) =>
      message.changes.some((change) => kinds.includes(change));
    if (includes(REWRITES)) return "refetch";
    return includes(STATE_CHANGES) ? "thread" : "ignored";
  }

  visit(): void {
    this.#cutoff = null;
  }

  setThread(json: string): void {
    const next = JSON.parse(json) as ThreadState;
    if (this.#cutoff?.attentionAt !== next.latestAttentionAt) {
      const isUnread =
        next.lastReadAt !== null && next.lastReadAt < next.latestAttentionAt;
      this.#cutoff = {
        attentionAt: next.latestAttentionAt,
        at: isUnread ? next.lastReadAt : null,
      };
    }
    this.#thread = next;
  }

  receive(json: string): "applied" | "ignored" | "refetch" {
    return this.#receive(JSON.parse(json) as ThreadTimelineReadResponse | null);
  }

  tag(): string | null {
    return this.#latest?.tag ?? null;
  }

  olderQuery(): string | null {
    const cursor = this.#loaded?.olderCursor ?? null;
    return cursor === null
      ? null
      : JSON.stringify({
          beforeAnchorSeq: String(cursor.anchorSeq),
          beforeAnchorId: cursor.anchorId,
          deferContent: "true",
        });
  }

  prepend(query: string, json: string): void {
    const loaded = this.#loaded;
    const asked = JSON.parse(query) as {
      beforeAnchorSeq: string;
      beforeAnchorId: string;
    };
    const right = {
      anchorSeq: Number(asked.beforeAnchorSeq),
      anchorId: asked.beforeAnchorId,
    };
    if (
      loaded === null ||
      !areTimelinePaginationCursorsEqual({ left: loaded.olderCursor, right })
    ) {
      return;
    }
    const page = JSON.parse(json) as ThreadTimelineResponse;
    this.#loaded = prependLoadedTimelinePage({
      current: loaded,
      olderCursor: page.timelinePage.olderCursor,
      olderRows: page.rows,
    });
  }

  recover(): void {
    if (this.#loaded === null || this.#latest === null) return;
    this.#loaded = recoverLoadedTimelineAfterStaleCursor({
      current: this.#loaded,
      latestTimeline: this.#latest,
      surfaceKey: this.#surfaceKey(this.#latest),
    });
  }

  release(): void {
    if (this.#loaded === null || this.#latest === null) return;
    this.#loaded = releaseLoadedRowsAboveLatestWindow({
      current: this.#loaded,
      latestTimeline: this.#latest,
      surfaceKey: this.#surfaceKey(this.#latest),
    });
  }

  setOpen(rowId: string, isOpen: boolean): void {
    this.#chosen.set(rowId, isOpen);
  }

  addDetail(rowId: string, json: string): void {
    const detail = this.#details.get(rowId);
    if (detail === undefined) return;
    const page = JSON.parse(json) as TimelineTurnSummaryDetailsResponse;
    detail.rows =
      detail.load === "loadingMore"
        ? [...page.rows, ...detail.rows]
        : page.rows;
    detail.olderCursor = page.olderCursor ?? null;
    detail.load = "loaded";
  }

  failDetail(rowId: string): void {
    const detail = this.#details.get(rowId);
    if (detail === undefined) return;
    detail.load = detail.load === "loadingMore" ? "loaded" : "failed";
  }

  loadDetail(rowId: string): void {
    const detail = this.#details.get(rowId);
    if (detail === undefined) return;
    const query = JSON.parse(detail.query) as Record<string, string>;
    if (detail.load === "loaded" && detail.olderCursor !== null) {
      detail.load = "loadingMore";
      query.beforeCursor = detail.olderCursor;
    } else {
      detail.load = "loading";
    }
    this.#requests.set(rowId, { rowId, query });
  }

  editSent(rowId: string, text: string, operationId: string): string | null {
    return editSent(this.#rawRows(), rowId, text, operationId);
  }

  reveal(seq: number): string {
    const path = pathTo(this.#viewRows(), seq);
    const top = path[0]?.id ?? null;
    for (const { id } of path.slice(0, -1)) this.#chosen.set(id, true);
    const last = path.at(-1);
    if (last !== undefined && last.kind !== "conversation") {
      this.#chosen.set(last.id, true);
    }
    const rows = this.#rows(this.#viewRows(), { ...TOP, isActive: false });
    const mail = gatherMail(rows, this.#cutoff?.at ?? null, () => true).find(
      (row) => row.kind === "mail" && row.messages.some(({ id }) => id === top),
    );
    if (mail !== undefined) this.#chosen.set(mail.id, true);
    const first = this.#loaded?.rows[0]?.sourceSeqStart ?? null;
    return JSON.stringify({
      rowId: mail?.id ?? top,
      isOlder:
        top === null &&
        first !== null &&
        seq < first &&
        (this.#loaded?.olderCursor ?? null) !== null,
    });
  }

  render(): string {
    const latest = this.#latest;
    const thread = this.#thread;
    const isRunning =
      thread !== null &&
      isRunningThreadRuntimeDisplayStatus(thread.displayStatus);
    const rawRows = this.#rawRows();
    const isRollUp = isRunning && thread.activeTurnDisplay === "rollup";
    const rows = this.#viewRows(rawRows);
    const working =
      latest !== null &&
      isRunning &&
      thread.status !== "stopping" &&
      !thread.hasPendingInteraction
        ? this.#working(latest, rawRows, isRollUp)
        : null;
    const isInRollUp = isRollUp && endsInRollUpStep(rawRows);
    this.#findOpenRows(rows, isRunning);
    this.#streamingId = isRunning ? streamingMessageId(rows) : null;
    const shown = gatherMail(
      this.#rows(
        rows,
        { ...TOP, isActive: isRunning },
        isInRollUp ? working?.label : undefined,
      ),
      this.#cutoff?.at ?? null,
      (id) => this.#isOpen(id),
    );
    const isNewAbove = this.#addDivider(shown, rows);
    const update: DisplayUpdate = {
      ...this.#changes(shown),
      working:
        working === null
          ? null
          : {
              ...working,
              label: isInRollUp ? null : working.label,
              startedAt: thread?.statusChangedAt ?? null,
            },
      hasOlder: (this.#loaded?.olderCursor ?? null) !== null,
      isNewAbove,
      work: this.#changedWork(latest),
      context: this.#changedContext(latest),
      requests: [...this.#requests.values()],
    };
    this.#requests.clear();
    return JSON.stringify(update);
  }

  #viewRows(rawRows = this.#rawRows()): ThreadTimelineViewRow[] {
    const thread = this.#thread;
    const isRunning =
      thread !== null &&
      isRunningThreadRuntimeDisplayStatus(thread.displayStatus);
    return buildTimelineViewRows(rawRows, {
      cache: this.#cache,
      rollUpOpenStep: isRunning && thread.activeTurnDisplay === "rollup",
    });
  }

  #changedWork(latest: ThreadTimelineResponse | null): DisplayWork[] | null {
    const work = latest === null ? [] : describeWork(latest);
    const json = JSON.stringify(work);
    if (json === this.#work) return null;
    this.#work = json;
    return work;
  }

  #changedContext(
    latest: ThreadTimelineResponse | null,
  ): DisplayUpdate["context"] {
    const usage = latest?.contextWindowUsage ?? null;
    const json = JSON.stringify(usage);
    if (json === this.#context) return null;
    this.#context = json;
    return { usage };
  }

  #receive(
    response: ThreadTimelineReadResponse | null,
  ): "applied" | "ignored" | "refetch" {
    const previous = this.#latest;
    if (response === null) return "refetch";
    if (!isThreadTimelineDelta(response)) {
      if (previous !== null && response.maxSeq < previous.maxSeq) {
        return "ignored";
      }
      this.#take(response);
      return "applied";
    }
    if (previous === null) return "refetch";
    const applied = applyThreadTimelineDelta(previous, response);
    if (applied === null) {
      return response.maxSeq > previous.maxSeq ? "refetch" : "ignored";
    }
    this.#take(applied);
    return "applied";
  }

  #take(timeline: ThreadTimelineResponse): void {
    const surfaceKey = this.#surfaceKey(timeline);
    this.#latest = timeline;
    this.#loaded = mergeLoadedTimelineWithLatest({
      current:
        this.#loaded ??
        buildLoadedTimelineState({
          historySnapshot: null,
          latestWindowEndSequence: null,
          latestRows: [],
          olderCursor: null,
          surfaceKey,
        }),
      latestTimeline: timeline,
      surfaceKey,
    });
  }

  #surfaceKey(timeline: ThreadTimelineResponse): string {
    return resolveLoadedTimelineSurfaceKey("", timeline);
  }

  #rawRows(): TimelineRow[] {
    const rows = appendPendingSteerRows(
      this.#loaded?.rows ?? [],
      this.#latest?.pendingSteers ?? [],
    );
    const thread = this.#thread;
    const isConfirmed = rows.some(
      (row) =>
        row.kind === "system" &&
        row.systemKind === "operation" &&
        row.operationKind === "thread-interrupted",
    );
    if (thread?.status !== "stopping" || isConfirmed) return rows;
    return [
      ...rows,
      {
        id: `${thread.id}:pending-stop`,
        threadId: thread.id,
        turnId: null,
        sourceSeqStart: 0,
        sourceSeqEnd: 0,
        startedAt: thread.updatedAt,
        createdAt: thread.updatedAt,
        kind: "system",
        systemKind: "operation",
        operationKind: "thread-interrupted",
        title: "Stop requested",
        detail: null,
        status: "pending",
        completedAt: null,
      },
    ];
  }

  #working(
    latest: ThreadTimelineResponse,
    rows: readonly TimelineRow[],
    isRollUp: boolean,
  ): Pick<DisplayWorking, "details"> & { label: string } {
    const thinking = latest.activeThinking;
    const details = thinking?.text.trim() ? thinking.text : null;
    if (thinking !== null) {
      const label = extractThinkingStatusLine(details ?? undefined);
      if (label !== null) this.#thinking = { id: thinking.id, label };
      return { label: label ?? "Thinking…", details };
    }
    const reasoning = isRollUp ? trailingRollUpReasoningRow(rows) : null;
    const label =
      reasoning === null
        ? null
        : (extractThinkingStatusLine(reasoning.detail) ??
          (this.#thinking?.id === (reasoning.reasoningId ?? reasoning.id)
            ? this.#thinking.label
            : null));
    return { label: label ?? "Working…", details };
  }

  #findOpenRows(
    rows: readonly ThreadTimelineViewRow[],
    isRunning: boolean,
  ): void {
    const found = collectTimelineAutoExpansionRowIds({
      rows,
      scopeActive: isRunning,
    });
    this.#autoOpen = new Set(found.liveExpandedRowIds);
    for (const id of found.terminalFrontierRowIds) {
      this.#keptOpen.delete(id);
      this.#keptOpen.add(id);
    }
    for (const id of this.#keptOpen) {
      if (this.#keptOpen.size <= MOST_KEPT_OPEN) break;
      this.#keptOpen.delete(id);
    }
  }

  #isOpen(id: string): boolean {
    return (
      this.#chosen.get(id) ?? (this.#autoOpen.has(id) || this.#keptOpen.has(id))
    );
  }

  #rows(
    rows: readonly ThreadTimelineViewRow[],
    scope: Scope,
    rollUpLabel?: string,
  ): DisplayRow[] {
    const activeGroupId = scope.isActive
      ? findActiveLatestBundleId(rows)
      : null;
    return rows.flatMap((row) =>
      row.kind === "conversation"
        ? [
            displayMessage(row, {
              isLive: row.id === this.#streamingId,
              isOpen: this.#isOpen(row.id),
            }),
          ]
        : this.#activity(row, scope, activeGroupId, rollUpLabel),
    );
  }

  #activity(
    row: ActivityRow,
    scope: Scope,
    activeGroupId: string | null,
    rollUpLabel: string | undefined,
  ): DisplayRow[] {
    const { id, startedAt } = row;
    const isCommand = row.kind === "work" && row.workKind === "command";
    if (isCommand) {
      const sent = parseSentThreadMessage(row);
      if (sent !== null) {
        return [sentMessage(id, startedAt, sent, this.#isOpen(id))];
      }
    }
    const isActiveGroup =
      row.kind === "bundle-summary" && row.id === activeGroupId;
    const base = {
      kind: "activity" as const,
      startedAt,
      tint: displayTint(row),
      isQuiet: isQuiet(row, isActiveGroup),
      isGroup:
        row.kind === "turn" ||
        row.kind === "step-summary" ||
        row.kind === "bundle-summary",
      bodies: [],
      children: [],
      load: null,
    };
    if (scope.isBundle && isCommand && row.approvalStatus === null) {
      const titles = buildTimelineActivityIntentTitles(row);
      if (titles.length > 0) {
        return titles.map((entry) => ({
          ...base,
          id: `${id}:${entry.id}`,
          title: displayTitle(entry.title),
          glyph: activityIntentTitleGlyph(entry),
          isExpandable: false,
          isOpen: false,
        }));
      }
    }
    const title = buildTimelineRowTitle(row, {
      summaryStyle: row.kind === "step-summary" ? "background" : "bundle",
      workStyle:
        row.kind === "work" && row.inClosedStep ? "summary" : "default",
      isActiveLatestBundle: isActiveGroup,
      ...(rollUpLabel === undefined ? {} : { rollUpIdleLabel: rollUpLabel }),
    });
    const canOpen = isExpandable(row);
    const isOpen = canOpen && this.#isOpen(id);
    const activity: DisplayActivity = {
      ...base,
      id,
      title: displayTitle(title),
      glyph: displayGlyph(row),
      isExpandable: canOpen,
      isOpen,
    };
    return [isOpen ? { ...activity, ...this.#inside(row, scope) } : activity];
  }

  #inside(
    row: ActivityRow,
    scope: Scope,
  ): Pick<DisplayActivity, "bodies" | "children" | "load"> {
    const source = scope.source ?? row;
    if (row.kind === "bundle-summary" || row.kind === "step-summary") {
      return {
        bodies: [],
        children: this.#rows(row.children, {
          isActive: false,
          isBundle: true,
          source: scope.source,
        }),
        load: null,
      };
    }
    if (row.kind === "turn") {
      const inner = { isActive: false, isBundle: false, source: scope.source };
      if (row.children !== null) {
        return {
          bodies: [],
          children: this.#rows(row.children, inner),
          load: null,
        };
      }
      const detail = this.#detail(row.id, source, null);
      return {
        bodies: [],
        children: this.#rows(
          buildTimelineViewRows(detail.rows, {
            cache: this.#cache,
            closedScope: true,
          }),
          inner,
        ),
        load: loadOf(detail),
      };
    }
    if (row.kind === "work" && row.workKind === "delegation") {
      const inner = {
        isActive: row.status === "pending",
        isBundle: false,
        source,
      };
      const bodies = displayBodies(row, "whole");
      if (row.childRows !== null) {
        return {
          bodies,
          children: this.#rows(row.childRows, inner),
          load: null,
        };
      }
      const detail = this.#detail(row.id, source, row.callId);
      const found = buildTimelineViewRows(detail.rows, {
        cache: this.#cache,
        closedScope: true,
      }).find(
        (candidate) =>
          candidate.kind === "work" &&
          candidate.workKind === "delegation" &&
          candidate.callId === row.callId,
      );
      const children =
        found?.kind === "work" && found.workKind === "delegation"
          ? (found.childRows ?? [])
          : [];
      return {
        bodies,
        children: this.#rows(children, { ...inner, isActive: false }),
        load: loadOf(detail),
      };
    }
    return { children: [], ...this.#content(row, source) };
  }

  #content(
    row: ActivityRow,
    source: Source,
  ): Pick<DisplayActivity, "bodies" | "load"> {
    const itemId = deferredTimelineContentItemId(row);
    if (itemId !== null) {
      const detail = this.#detail(row.id, source, itemId);
      if (detail.load !== "loaded" && detail.rows.length === 0) {
        return { bodies: [], load: loadOf(detail) };
      }
      const whole = resolveDeferredTimelineContent(row, detail.rows);
      return whole === null || whole.kind === "conversation"
        ? { bodies: [], load: "failed" }
        : { bodies: displayBodies(whole, "whole"), load: null };
    }
    if (
      row.kind !== "work" ||
      (row.workKind !== "command" && row.workKind !== "tool") ||
      row.outputPreview === undefined
    ) {
      return { bodies: displayBodies(row, "whole"), load: null };
    }
    const isKept =
      row.outputPreview.experimental_fullOutputAvailability !==
      "retention-expired";
    if (!isKept || row.turnId === null || row.status === "pending") {
      return { bodies: displayBodies(row, "pending"), load: null };
    }
    const detail = this.#detail(row.id, source, row.callId);
    const match = detail.rows.find(
      (candidate) =>
        candidate.kind === "work" &&
        candidate.workKind === row.workKind &&
        candidate.callId === row.callId,
    );
    if (
      match?.kind === "work" &&
      (match.workKind === "command" || match.workKind === "tool")
    ) {
      const isWhole = match.outputPreview === undefined;
      return {
        bodies: displayBodies(match, isWhole ? "whole" : "failed"),
        load: null,
      };
    }
    const state: OutputState = detail.load === "loading" ? "loading" : "failed";
    return { bodies: displayBodies(row, state), load: null };
  }

  #detail(rowId: string, source: Source, itemId: string | null): Detail {
    const query = {
      turnId: source.turnId ?? "",
      sourceSeqStart: String(source.sourceSeqStart),
      sourceSeqEnd: String(source.sourceSeqEnd),
      deferContent: "true",
      ...(itemId === null ? {} : { itemId }),
    };
    const key = JSON.stringify(query);
    const known = this.#details.get(rowId);
    if (known?.query === key) return known;
    const detail: Detail = {
      query: key,
      rows: known?.rows ?? [],
      olderCursor: null,
      load: source.turnId === null ? "failed" : "loading",
    };
    this.#details.set(rowId, detail);
    if (source.turnId !== null) this.#requests.set(rowId, { rowId, query });
    return detail;
  }

  #addDivider(
    shown: DisplayRow[],
    rows: readonly ThreadTimelineViewRow[],
  ): boolean {
    const cutoff = this.#cutoff?.at ?? null;
    if (cutoff === null) return false;
    const first = rows[0];
    const isAbove =
      (this.#loaded?.olderCursor ?? null) !== null &&
      first !== undefined &&
      first.startedAt > cutoff;
    if (isAbove) return true;
    const index = shown.findIndex(
      (row) => row.startedAt > cutoff && row.kind !== "user",
    );
    if (index > 0) {
      shown.splice(index, 0, {
        kind: "divider",
        id: "unread-divider",
        startedAt: cutoff,
      });
    }
    return false;
  }

  #changes(
    shown: readonly DisplayRow[],
  ): Pick<DisplayUpdate, "order" | "rows"> {
    const next = new Map<string, string>();
    const rows: DisplayRow[] = [];
    for (const row of shown) {
      const json = JSON.stringify(row);
      next.set(row.id, json);
      if (this.#sent.get(row.id) !== json) rows.push(row);
    }
    this.#sent = next;
    const order = [...next.keys()];
    const key = order.join("\n");
    const isSame = key === this.#order;
    this.#order = key;
    return { order: isSame ? null : order, rows };
  }
}

function loadOf(detail: Detail): DisplayLoad {
  if (detail.load === "loading") {
    return detail.rows.length === 0 ? "loading" : null;
  }
  if (detail.load === "loaded") {
    return detail.olderCursor === null ? null : "more";
  }
  return detail.load;
}

function insideOf(
  row: ThreadTimelineViewRow,
): readonly ThreadTimelineViewRow[] {
  if (row.kind === "conversation") return [];
  if (row.kind === "work") {
    return row.workKind === "delegation" ? (row.childRows ?? []) : [];
  }
  return "children" in row ? (row.children ?? []) : [];
}

function pathTo(
  rows: readonly ThreadTimelineViewRow[],
  seq: number,
): ThreadTimelineViewRow[] {
  for (const row of rows) {
    if (row.kind === "conversation" && row.messageSeq === seq) return [row];
    const inside = pathTo(insideOf(row), seq);
    if (inside.length > 0) return [row, ...inside];
  }
  const folded = rows.find(
    (row) =>
      row.kind === "turn" &&
      row.children === null &&
      row.sourceSeqStart <= seq &&
      seq <= row.sourceSeqEnd,
  );
  return folded === undefined ? [] : [folded];
}

function streamingMessageId(
  rows: readonly ThreadTimelineViewRow[],
): string | null {
  let candidates = rows;
  for (;;) {
    const last = candidates.at(-1);
    if (last === undefined) return null;
    if (last.kind === "conversation") {
      return last.role === "assistant" ? last.id : null;
    }
    if (last.kind === "turn" && last.status === "pending" && last.children) {
      candidates = last.children;
    } else if (
      last.kind === "work" &&
      last.workKind === "delegation" &&
      last.status === "pending" &&
      last.childRows
    ) {
      candidates = last.childRows;
    } else {
      return null;
    }
  }
}

export function createTimeline(): Timeline {
  return new Timeline();
}
export { pageDocument, pageTheme, pageTokens } from "./pages.js";
export { describePlaces } from "./places.js";
export {
  createBody,
  describeHistory,
  describeOptions,
  mergeUnsent,
  sendBody,
} from "./prompt.js";
export { describeQueue, editQueued } from "./queue.js";
export { describeRequests } from "./requests.js";
export { describeStep } from "./step.js";
export {
  learnThreads,
  suggestCommands,
  suggestMentions,
} from "./suggestions.js";
export { describeThreadWork } from "./work.js";
export type { Timeline };
