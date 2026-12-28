import {
  cut,
  inOneLine,
  LONGEST_NAME,
  LONGEST_TEXT,
  withoutCoordinator,
  type FlockState,
  type QueueEntry,
} from "./flock.js";

const LARGEST = 4096;
const LINE = 17;
const SHORT = 20;
export const PATIENCE = 15 * 60_000;

export interface Alert {
  title: string;
  body: string;
}

const RELEVANCE: Readonly<Record<string, number>> = {
  stuck: 100,
  failed: 100,
  question: 80,
  secret: 80,
  approval: 80,
  plan: 80,
  ready: 40,
};

const HEADLINES: Readonly<Record<string, string>> = {
  stuck: "is stuck",
  question: "asks",
  secret: "needs a key",
  approval: "asks first",
  plan: "has a plan",
};

export function alertFor(entry: QueueEntry): Alert {
  const name = cut(
    withoutCoordinator(entry.coordinator?.title ?? entry.title),
    LONGEST_NAME,
  );
  return {
    title: `${name} ${HEADLINES[entry.kind] ?? "asks"}`,
    body: cut(inOneLine(entry.short ?? entry.text), LONGEST_TEXT),
  };
}

function bodyOf(
  state: FlockState,
  event: Record<string, unknown>,
  alert: Alert | null,
): string {
  return JSON.stringify({
    aps: {
      timestamp: state.asOf,
      ...event,
      "content-state": state,
      "stale-date": state.asOf + PATIENCE / 1000,
      "relevance-score": RELEVANCE[state.card?.kind ?? ""] ?? 20,
      ...(alert ? { alert: { ...alert, sound: "default" } } : {}),
    },
  });
}

function fitting(
  write: (state: FlockState, alert: Alert | null) => string,
  state: FlockState,
  alert: Alert | null,
): string {
  const lines = Buffer.from(state.lines, "base64");
  for (let count = lines.length / LINE; count >= 0; count -= 5) {
    const fewer = lines.subarray(0, count * LINE).toString("base64");
    const body = write({ ...state, lines: fewer }, alert);
    if (Buffer.byteLength(body) <= LARGEST) return body;
  }
  const card = state.card && {
    ...state.card,
    answer: undefined,
    what: cut(state.card.what, SHORT),
  };
  const less = { ...state, card, lines: "" };
  const words = alert && { ...alert, body: cut(alert.body, SHORT) };
  const body = write(less, words);
  return Buffer.byteLength(body) <= LARGEST
    ? body
    : write({ ...less, water: undefined }, words);
}

export const update = (state: FlockState, alert: Alert | null) =>
  fitting(
    (fit, words) => bodyOf(fit, { event: "update" }, words),
    state,
    alert,
  );

export const start = (state: FlockState, alert: Alert, server: string) =>
  fitting(
    (fit, words) =>
      bodyOf(
        fit,
        {
          event: "start",
          "attributes-type": "FlockAttributes",
          attributes: { serverID: server, startedAt: state.asOf },
          "input-push-token": 1,
        },
        words,
      ),
    state,
    alert,
  );

export const REFRESH = JSON.stringify({ aps: { "content-changed": true } });
