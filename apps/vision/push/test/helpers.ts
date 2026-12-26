import { generateKeyPairSync } from "node:crypto";
import { createServer, type IncomingHttpHeaders } from "node:http2";
import type { AddressInfo } from "node:net";
import type { Registration } from "../src/contract.js";
import type { KeyValue } from "../src/devices.js";
import type { Queue, QueueEntry } from "../src/flock.js";

export const NOW = 1_800_000_000_000;
export const MINUTE = 60_000;

export const madeUpKey = () =>
  generateKeyPairSync("ec", { namedCurve: "prime256v1" });
export const inPem = (key: ReturnType<typeof madeUpKey>["privateKey"]) =>
  key.export({ format: "pem", type: "pkcs8" }).toString();

export const tokenOf = (digit: string) => digit.repeat(64);

export function kvInMemory(): KeyValue & { stored: Map<string, string> } {
  const stored = new Map<string, string>();
  return {
    stored,
    get: async <T>(key: string) => {
      const value = stored.get(key);
      return value === undefined ? undefined : (JSON.parse(value) as T);
    },
    set: async (key, value) => {
      stored.set(key, JSON.stringify(value));
    },
  };
}

export const registration = (
  changes: Partial<Registration> = {},
): Registration => ({
  device: "device-one",
  app: "app.example.bbvision",
  environment: "production",
  server: "server-one",
  start: tokenOf("a"),
  activity: tokenOf("b"),
  widgets: null,
  ...changes,
});

export const entry = (
  id: string,
  changes: Partial<QueueEntry> = {},
): QueueEntry => ({
  id,
  kind: "question",
  threadId: `thr_${id}`,
  projectId: "proj_demo",
  title: "Dark theme",
  coordinator: { threadId: "thr_harbor", title: "Harbor Coordinator" },
  since: NOW - 5 * MINUTE,
  text: "Which teal should it use?",
  short: "Which teal?",
  options: [],
  recommended: null,
  multiSelect: false,
  waiting: 0,
  questions: null,
  ...changes,
});

export const queue = (
  entries: QueueEntry[] = [],
  changes: Partial<Queue> = {},
): Queue => ({
  entries,
  held: [],
  coordinators: { working: 3 },
  pulls: { open: 5, draft: 2, failing: 1 },
  issues: 8,
  ...changes,
});

export interface Heard {
  path: string;
  headers: IncomingHttpHeaders;
  body: string;
}

export async function standInForApple(
  answer: (
    heard: Heard,
  ) => { status: number; reason?: string } | null = () => ({
    status: 200,
  }),
) {
  const heard: Heard[] = [];
  let connections = 0;
  const server = createServer();
  const sessions = new Set<{ destroy(): void }>();
  server.on("session", (session) => {
    connections += 1;
    sessions.add(session);
    session.on("close", () => sessions.delete(session));
    session.on("error", () => {});
  });
  server.on("stream", (stream, headers) => {
    let body = "";
    stream.setEncoding("utf8");
    stream.on("error", () => {});
    stream.on("data", (chunk: string) => (body += chunk));
    stream.on("end", () => {
      const request = { path: String(headers[":path"]), headers, body };
      heard.push(request);
      const said = answer(request);
      if (!said) return;
      stream.respond({ ":status": said.status });
      stream.end(said.reason ? JSON.stringify({ reason: said.reason }) : "");
    });
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  const { port } = server.address() as AddressInfo;
  const origin = `http://127.0.0.1:${String(port)}`;
  return {
    heard,
    origin,
    origins: { development: origin, production: origin },
    connections: () => connections,
    close: () =>
      new Promise<void>((resolve) => {
        for (const session of sessions) session.destroy();
        server.close(() => resolve());
      }),
  };
}
