import { createPrivateKey, sign, type KeyObject } from "node:crypto";
import {
  connect,
  constants,
  type ClientHttp2Session,
  type IncomingHttpHeaders,
} from "node:http2";
import { z } from "zod";
import type { Registration } from "./contract.js";

export type Environment = Registration["environment"];

export interface Push {
  app: string;
  environment: Environment;
  token: string;
  type: "liveactivity" | "widgets";
  priority: 5 | 10;
  expiresAt: number;
  body: string;
}

export type Outcome =
  | { kind: "sent" }
  | { kind: "gone"; reason: string }
  | { kind: "later"; reason: string }
  | { kind: "refused"; reason: string };

export interface Credentials {
  key: KeyObject;
  keyId: string;
  teamId: string;
}

export const APPLE: Readonly<Record<Environment, string>> = {
  development: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};

const TOKEN_LIFE = 45 * 60_000;
const PATIENCE = 15_000;
const GONE = new Set([
  "BadDeviceToken",
  "DeviceTokenNotForTopic",
  "ExpiredToken",
  "Unregistered",
]);
const answerSchema = z.object({ reason: z.string().max(100) });

export function readKey(text: string): KeyObject {
  const base64 = text
    .replace(/-----[^-]*-----/gu, "")
    .replace(/\\[rn]/gu, "")
    .replace(/\s/gu, "");
  let key: KeyObject;
  try {
    key = createPrivateKey({
      key: Buffer.from(base64, "base64"),
      format: "der",
      type: "pkcs8",
    });
  } catch {
    throw new Error("That isn't a push key from Apple (.p8).");
  }
  if (key.asymmetricKeyDetails?.namedCurve !== "prime256v1")
    throw new Error("That isn't a push key from Apple (.p8).");
  return key;
}

const inBase64 = (value: object) =>
  Buffer.from(JSON.stringify(value)).toString("base64url");

function signIn({ key, keyId, teamId }: Credentials, now: number): string {
  const claims = `${inBase64({ alg: "ES256", kid: keyId })}.${inBase64({ iss: teamId, iat: Math.floor(now / 1000) })}`;
  const signature = sign("sha256", Buffer.from(claims), {
    key,
    dsaEncoding: "ieee-p1363",
  });
  return `${claims}.${signature.toString("base64url")}`;
}

function outcomeOf(status: number, body: string): Outcome {
  if (status === 200) return { kind: "sent" };
  let said: unknown = null;
  try {
    said = JSON.parse(body);
  } catch {}
  const reason =
    answerSchema.safeParse(said).data?.reason ?? `HTTP ${String(status)}`;
  if (status === 410 || GONE.has(reason)) return { kind: "gone", reason };
  if (status === 429 || status >= 500) return { kind: "later", reason };
  return { kind: "refused", reason };
}

export function createApns({
  credentials,
  origins = APPLE,
  now = Date.now,
  patience = PATIENCE,
}: {
  credentials: Credentials;
  origins?: Readonly<Record<Environment, string>>;
  now?: () => number;
  patience?: number;
}) {
  let signedIn: { token: string; at: number } | null = null;

  const authorization = () => {
    const time = now();
    if (!signedIn || Math.abs(time - signedIn.at) >= TOKEN_LIFE)
      signedIn = { token: signIn(credentials, time), at: time };
    return `bearer ${signedIn.token}`;
  };

  const sendOver = (session: ClientHttp2Session, push: Push) =>
    new Promise<Outcome>((resolve) => {
      const fail = (reason: string) => resolve({ kind: "later", reason });
      const request = session.request({
        [constants.HTTP2_HEADER_METHOD]: "POST",
        [constants.HTTP2_HEADER_PATH]: `/3/device/${push.token}`,
        authorization: authorization(),
        "apns-topic": `${push.app}.push-type.${push.type}`,
        "apns-push-type": push.type,
        "apns-priority": String(push.priority),
        "apns-expiration": String(Math.floor(push.expiresAt / 1000)),
        "content-type": "application/json",
      });
      let status = 0;
      let answer = "";
      request.setEncoding("utf8");
      request.setTimeout(patience, () => {
        fail("No answer");
        request.close(constants.NGHTTP2_CANCEL);
      });
      request.on("response", (headers: IncomingHttpHeaders) => {
        status = Number(headers[":status"] ?? 0);
      });
      request.on("data", (chunk: string) => {
        if (answer.length < 4096) answer += chunk;
      });
      request.on("error", () => fail("No connection"));
      request.on("close", () => {
        if (status === 0) return fail("No connection");
        const outcome = outcomeOf(status, answer);
        if (outcome.kind === "refused") signedIn = null;
        resolve(outcome);
      });
      request.end(push.body);
    });

  return async function send(pushes: readonly Push[]): Promise<Outcome[]> {
    const sessions = new Map<Environment, ClientHttp2Session>();
    const sessionFor = (environment: Environment) => {
      const known = sessions.get(environment);
      if (known) return known;
      const session = connect(origins[environment]);
      session.on("error", () => {});
      session.setTimeout(patience, () => session.destroy());
      sessions.set(environment, session);
      return session;
    };
    try {
      return await Promise.all(
        pushes.map(async (push): Promise<Outcome> => {
          try {
            return await sendOver(sessionFor(push.environment), push);
          } catch {
            return { kind: "later", reason: "No connection" };
          }
        }),
      );
    } finally {
      for (const session of sessions.values()) session.close();
    }
  };
}
export type Send = ReturnType<typeof createApns>;
