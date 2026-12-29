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
  type TimelineCommandWorkRow,
  type TimelineNonOperationSystemRow,
  type TimelineRow,
  type TimelineTurnSummaryDetailsResponse,
} from "@bb/server-contract";
import {
  buildTimelineRowTitle,
  buildTimelineViewRows,
  createTimelineViewRowsCache,
  parseSentThreadMessage,
  type ThreadTimelineViewRow,
} from "@bb/thread-view";
import {
  type ActivityViewRow,
  callBody,
  displayBodies,
  displayGlyph,
  displayTint,
  displayTitle,
  isExpandable,
  isQuiet,
} from "./activity.js";
import type {
  DisplayActivity,
  DisplayCallContent,
  DisplayLoad,
  DisplayRequest,
  DisplayRow,
  DisplayRun,
  DisplayUpdate,
  DisplayWork,
  DisplayWorking,
} from "./display.js";
import { editSent } from "./edits.js";
import { faultOf, gatherFaults } from "./faults.js";
import { gatherMail } from "./mail.js";
import { withMentions } from "./mentions.js";
import { displayMessage, sentMessage } from "./messages.js";
import {
  type CallRow,
  displayCall,
  displayPicture,
  isCall,
  isPendingMessage,
  isThought,
  latestThought,
  plainThought,
  thoughtBody,
  splitAfterPictures,
  type ThoughtRow,
  thoughtLabel,
} from "./runs.js";
import { Origins } from "./origins.js";
import { isSentPicture, sentPictures } from "./sent.js";
import { lookOf } from "./looks/index.js";
import { insideOf } from "./inside.js";
import { JobStarts } from "./outputs.js";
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
}

type ActivityRow = Exclude<TimelineRow, { kind: "conversation" }>;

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
  source: Source | null;
}

interface Call {
  row: CallRow;
  thoughts: ThoughtRow[];
  source: Source | null;
}

const MOST_KEPT_OPEN = 24;
const REWRITES: readonly ThreadChangeKind[] = [
  "history-rewritten",
  "history-compacted",
];
const STATE_CHANGES: readonly ThreadChangeKind[] = [
  "archived-changed",
  "environment-changed",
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
  #sentPictures: readonly string[] = [];
  #origins = new Origins();
  #keptOpen = new Set<string>();
  #details = new Map<string, Detail>();
  #requests = new Map<string, DisplayRequest>();
  #cache = createTimelineViewRowsCache();
  #calls = new Map<string, Call>();
  #runs = new Map<string, { rows: TimelineRow[]; run: DisplayRun }>();
  #runTexts = new WeakMap<DisplayRow, string>();
  #sent = new Map<string, string>();
  #order = "";
  #work = "[]";
  #jobStarts = new JobStarts();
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
    if (!query.turnId) return;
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

  originsQuery(): string | null {
    return this.#origins.query(this.#rawRows());
  }

  addOrigins(json: string): void {
    this.#origins.add(this.#rawRows(), json);
  }

  reveal(seq: number): string {
    const path = pathTo(this.#rawRows(), seq);
    const top = path[0]?.id ?? null;
    for (const { id } of path.slice(0, -1)) this.#chosen.set(id, true);
    const last = path.at(-1);
    if (last !== undefined && last.kind !== "conversation") {
      this.#chosen.set(last.id, true);
    }
    const rawRows = this.#rawRows();
    this.#sentPictures = sentPictures(rawRows);
    const rows = this.#rows(rawRows, { isActive: false, source: null });
    const mail = gatherMail(rows, this.#cutoff?.at ?? null).find(
      (row) => row.kind === "mail" && row.messages.some(({ id }) => id === top),
    );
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
    const rows = this.#rawRows();
    this.#sentPictures = sentPictures(rows);
    const working =
      latest !== null &&
      isRunning &&
      thread.status !== "stopping" &&
      !thread.hasPendingInteraction
        ? this.#working(latest, rows)
        : null;
    this.#findOpenRows(rows, isRunning);
    this.#streamingId = isRunning ? streamingMessageId(rows) : null;
    const shown = withMentions(
      gatherMail(
        this.#rows(rows, { isActive: isRunning, source: null }),
        this.#cutoff?.at ?? null,
      ),
      thread?.id ?? null,
    );
    const isNewAbove = this.#addDivider(shown, rows);
    const update: DisplayUpdate = {
      ...this.#changes(shown),
      working:
        working === null
          ? null
          : { ...working, startedAt: thread?.statusChangedAt ?? null },
      hasOlder: (this.#loaded?.olderCursor ?? null) !== null,
      isNewAbove,
      work: this.#changedWork(latest, rows),
      context: this.#changedContext(latest),
      requests: [...this.#requests.values()],
    };
    this.#requests.clear();
    return JSON.stringify(update);
  }

  call(id: string, isWhole: boolean): string {
    const call = this.#calls.get(id);
    if (call === undefined) return "null";
    for (const { id: rowId } of [call.row, ...call.thoughts]) {
      if (this.#details.get(rowId)?.load === "failed") this.loadDetail(rowId);
    }
    const { body, known, load } = this.#wholeCall(call, isWhole);
    const thoughts = isWhole
      ? call.thoughts.map((row) => this.#wholeThought(row, call.source))
      : [];
    const requests = [load, ...thoughts.map((thought) => thought.load)].filter(
      (request) => request !== null,
    );
    for (const { rowId } of requests) this.#requests.delete(rowId);
    const content: DisplayCallContent = {
      look: known === null || isWhole ? null : lookOf(known, this.#rawRows()),
      body,
      thoughts: thoughts.flatMap(({ text }) => text ?? []),
      requests,
    };
    return JSON.stringify(content);
  }

  #changedWork(
    latest: ThreadTimelineResponse | null,
    rows: readonly TimelineRow[],
  ): DisplayWork[] | null {
    const starts = this.#jobStarts.find(
      latest?.activeBackgroundCommands ?? [],
      rows,
      (row) => this.#wholeCommand(row),
    );
    const work = latest === null ? [] : describeWork(latest, starts);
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
  ): Pick<DisplayWorking, "details" | "label"> {
    const lost = latestReconnect(rows);
    if (
      lost !== null &&
      (latest.activeThinking?.updatedAt ?? 0) <= lost.startedAt
    ) {
      const details = [lost.title, lost.detail].filter(Boolean).join("\n\n");
      return { label: "Reconnecting…", details };
    }
    const thought = latest.activeThinking ?? latestThought(rows);
    if (thought === null) return { label: "Working…", details: null };
    const isActive = "text" in thought;
    const id = isActive ? thought.id : (thought.reasoningId ?? thought.id);
    const text = isActive ? thought.text : thought.detail;
    const label = thoughtLabel(text);
    if (label !== null) this.#thinking = { id, label };
    const known = this.#thinking?.id === id ? this.#thinking.label : null;
    return {
      label: label ?? known ?? (isActive ? "Thinking…" : "Working…"),
      details: text === null ? null : thoughtBody(text, label),
    };
  }

  #findOpenRows(rows: readonly TimelineRow[], isRunning: boolean): void {
    const found = collectTimelineAutoExpansionRowIds({
      rows: rows.map((row) => this.#viewOf(row)),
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

  #viewOf<Row extends TimelineRow>(row: Row): ThreadTimelineViewRow {
    const [view] = buildTimelineViewRows([row], { cache: this.#cache });
    if (view === undefined) throw new Error("A row without a view");
    return view;
  }

  #rows(rows: readonly TimelineRow[], scope: Scope): DisplayRow[] {
    const shown: DisplayRow[] = [];
    let step: (CallRow | ThoughtRow)[] = [];
    const endStep = (isLive: boolean) => {
      shown.push(...this.#step(step, scope, isLive));
      step = [];
    };
    for (const row of rows) {
      if (isSentPicture(row, this.#sentPictures) || isReconnect(row)) continue;
      if (isCall(row) || isThought(row)) {
        step.push(row);
        continue;
      }
      endStep(scope.isActive && isPendingMessage(row));
      const fault = faultOf(row);
      if (fault !== null) shown.push(fault);
      else if (row.kind !== "conversation") {
        shown.push(this.#activity(row, scope));
      } else {
        const isLive = row.id === this.#streamingId;
        const isOpen = this.#isOpen(row.id);
        const plugin =
          row.role === "user" ? this.#origins.of(row.messageSeq) : null;
        shown.push(displayMessage(row, { isLive, isOpen, plugin }));
      }
    }
    endStep(scope.isActive);
    return gatherFaults(shown);
  }

  #step(
    rows: (CallRow | ThoughtRow)[],
    scope: Scope,
    isLive: boolean,
  ): DisplayRow[] {
    if (!rows.some(isCall)) {
      return isLive ? [] : rows.map((row) => this.#activity(row, scope));
    }
    const parts = splitAfterPictures(rows);
    return parts.flatMap((part, index) =>
      this.#run(part, scope, isLive && index === parts.length - 1),
    );
  }

  #run(
    rows: (CallRow | ThoughtRow)[],
    scope: Scope,
    isLive: boolean,
  ): DisplayRow[] {
    const first = rows.find(isCall);
    if (first === undefined) return [];
    const id = `run:${first.id}`;
    const known = this.#runs.get(id);
    if (
      known?.run.isLive === isLive &&
      known.rows.length === rows.length &&
      known.rows.every((row, index) => row === rows[index])
    ) {
      return [known.run];
    }
    let thoughts: ThoughtRow[] = [];
    let last: Call | null = null;
    for (const row of rows) {
      if (!isCall(row)) {
        thoughts.push(row);
        continue;
      }
      last = { row, thoughts, source: scope.source };
      this.#calls.set(row.id, last);
      thoughts = [];
    }
    last?.thoughts.push(...thoughts);
    const calls = rows.filter(isCall);
    const run: DisplayRun = {
      kind: "run",
      id,
      startedAt: rows[0]?.startedAt ?? first.startedAt,
      isLive,
      calls: calls
        .filter((row) => displayPicture(row) === null)
        .map(displayCall),
      pictures: calls.map(displayPicture).filter((picture) => picture !== null),
    };
    this.#runs.set(id, { rows, run });
    return [run];
  }

  #activity(row: ActivityRow, scope: Scope): DisplayRow {
    const { id, startedAt } = row;
    if (row.kind === "work" && row.workKind === "command") {
      const sent = parseSentThreadMessage(row);
      if (sent !== null) {
        return sentMessage(id, startedAt, sent, this.#isOpen(id));
      }
    }
    const view = this.#viewOf(row) as ActivityViewRow;
    const canOpen = isExpandable(view);
    const isOpen = canOpen && this.#isOpen(id);
    const activity: DisplayActivity = {
      kind: "activity",
      id,
      startedAt,
      title: displayTitle(
        buildTimelineRowTitle(view, {
          summaryStyle: "bundle",
          workStyle: "default",
          isActiveLatestBundle: false,
        }),
      ),
      glyph: displayGlyph(view),
      tint: displayTint(view),
      isQuiet: isQuiet(view),
      isExpandable: canOpen,
      isOpen,
      isGroup: row.kind === "turn",
      bodies: [],
      children: [],
      load: null,
    };
    return isOpen
      ? { ...activity, ...this.#inside(row, view, scope) }
      : activity;
  }

  #inside(
    row: ActivityRow,
    view: ActivityViewRow,
    scope: Scope,
  ): Pick<DisplayActivity, "bodies" | "children" | "load"> {
    const source = scope.source ?? row;
    if (row.kind === "turn") {
      const inner = { isActive: false, source: scope.source };
      if (row.children !== null) {
        const children = this.#rows(row.children, inner);
        return { bodies: [], children, load: null };
      }
      const detail = this.#detail(row.id, source, null);
      const children = this.#rows(detail.rows, inner);
      return { bodies: [], children, load: loadOf(detail) };
    }
    if (row.kind === "work" && row.workKind === "delegation") {
      const bodies = displayBodies(view);
      if (row.childRows !== null) {
        const inner = { isActive: row.status === "pending", source };
        const children = this.#rows(row.childRows, inner);
        return { bodies, children, load: null };
      }
      const detail = this.#detail(row.id, source, row.callId);
      const found = detail.rows.find(
        (candidate) =>
          candidate.kind === "work" &&
          candidate.workKind === "delegation" &&
          candidate.callId === row.callId,
      );
      const rows =
        found?.kind === "work" && found.workKind === "delegation"
          ? (found.childRows ?? [])
          : [];
      const children = this.#rows(rows, { isActive: false, source });
      return { bodies, children, load: loadOf(detail) };
    }
    const { whole, load } = this.#whole(view, row.id, source);
    const isKnown = whole !== null && whole.kind !== "conversation";
    return { bodies: isKnown ? displayBodies(whole) : [], children: [], load };
  }

  #whole(
    view: ThreadTimelineViewRow,
    rowId: string,
    source: Source,
  ): { whole: ThreadTimelineViewRow | null; load: DisplayLoad } {
    const itemId = deferredTimelineContentItemId(view);
    if (itemId === null) return { whole: view, load: null };
    const detail = this.#detail(rowId, source, itemId);
    if (detail.load !== "loaded" && detail.rows.length === 0) {
      return { whole: null, load: loadOf(detail) };
    }
    const whole = resolveDeferredTimelineContent(view, detail.rows);
    return { whole, load: whole === null ? "failed" : null };
  }

  #wholeCommand(row: TimelineCommandWorkRow): TimelineCommandWorkRow | null {
    const source = this.#calls.get(row.id)?.source ?? row;
    const { whole } = this.#whole(row, row.id, source);
    return whole?.kind === "work" && whole.workKind === "command"
      ? whole
      : null;
  }

  #wholeThought(
    row: ThoughtRow,
    source: Source | null,
  ): { text: string | null; load: DisplayRequest | null } {
    const { whole } = this.#whole(row, row.id, source ?? row);
    const load = this.#requests.get(row.id) ?? null;
    const text = whole?.kind === "system" ? whole.detail : null;
    return { text: text === null ? null : plainThought(text), load };
  }

  #wholeCall(
    { row, source }: Call,
    isWhole: boolean,
  ): {
    body: DisplayCallContent["body"];
    known: CallRow | null;
    load: DisplayRequest | null;
  } {
    const isDeferred = deferredTimelineContentItemId(row) !== null;
    const preview = "outputPreview" in row ? row.outputPreview : undefined;
    const isKept =
      preview !== undefined &&
      preview.experimental_fullOutputAvailability !== "retention-expired" &&
      row.turnId !== null &&
      row.status !== "pending";
    if (!isDeferred && !(isWhole && isKept)) {
      return { body: callBody(row, "pending"), known: row, load: null };
    }
    const detail = this.#detail(row.id, source ?? row, row.callId);
    const load = this.#requests.get(row.id) ?? null;
    const known = resolveDeferredTimelineContent(
      { ...row, contentDeferred: true } as CallRow,
      detail.rows,
    ) as CallRow | null;
    if (known !== null) {
      const isCut = "outputPreview" in known && known.outputPreview;
      const state = isCut || detail.load !== "loaded" ? "failed" : "whole";
      return { body: callBody(known, state), known, load };
    }
    const state = detail.load === "loading" ? "loading" : "failed";
    return {
      body: isDeferred ? null : callBody(row, state),
      known: isDeferred ? null : row,
      load,
    };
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

  #textOf(row: DisplayRow): string {
    if (row.kind !== "run") return JSON.stringify(row);
    const known = this.#runTexts.get(row);
    if (known !== undefined) return known;
    const text = JSON.stringify(row);
    this.#runTexts.set(row, text);
    return text;
  }

  #addDivider(shown: DisplayRow[], rows: readonly TimelineRow[]): boolean {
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
      const json = this.#textOf(row);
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

function pathTo(rows: readonly TimelineRow[], seq: number): TimelineRow[] {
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

function isReconnect(row: TimelineRow): row is TimelineNonOperationSystemRow {
  return row.kind === "system" && row.systemKind === "reconnect";
}

function latestReconnect(
  rows: readonly TimelineRow[],
): TimelineNonOperationSystemRow | null {
  const last = rows.filter((row) => !isPendingMessage(row)).at(-1);
  if (last?.kind === "turn" && last.status === "pending") {
    return latestReconnect(last.children ?? []);
  }
  return last !== undefined && isReconnect(last) ? last : null;
}

function streamingMessageId(rows: readonly TimelineRow[]): string | null {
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
export { learnPlaces, searchPalette } from "./palette.js";
export { pageDocument, pageTheme, pageTokens } from "./pages.js";
export { describePlaces } from "./places.js";
export {
  createBody,
  describeHistory,
  describeOptions,
  mergeUnsent,
  sendBody,
} from "./prompt.js";
export { describePictures } from "./pictures.js";
export { describeQueue, editQueued } from "./queue.js";
export { describeRequests } from "./requests.js";
export { describeStep } from "./step.js";
export {
  askLooser,
  learnArchived,
  learnThreads,
  suggestCommands,
  suggestMentions,
} from "./suggestions.js";
export type { Timeline };
