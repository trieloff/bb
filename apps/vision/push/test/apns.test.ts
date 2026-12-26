import { verify } from "node:crypto";
import { afterEach, describe, expect, it } from "vitest";
import { createApns, readKey, type Push } from "../src/apns.js";
import {
  inPem,
  madeUpKey,
  MINUTE,
  NOW,
  standInForApple,
  tokenOf,
} from "./helpers.js";

const { privateKey, publicKey } = madeUpKey();
const credentials = {
  key: privateKey,
  keyId: "KEY1234567",
  teamId: "TEAM123456",
};
const push = (changes: Partial<Push> = {}): Push => ({
  app: "app.example.bbvision",
  environment: "production",
  token: tokenOf("b"),
  type: "liveactivity",
  priority: 5,
  expiresAt: NOW + 15 * MINUTE,
  body: "{}",
  ...changes,
});

const closing: (() => Promise<void>)[] = [];
const apple = async (...args: Parameters<typeof standInForApple>) => {
  const server = await standInForApple(...args);
  closing.push(server.close);
  return server;
};
afterEach(async () => {
  await Promise.all(closing.splice(0).map((close) => close()));
});

const bearerOf = (authorization: unknown) => {
  const [header, claims, signature] = String(authorization)
    .replace("bearer ", "")
    .split(".") as [string, string, string];
  const read = (part: string) =>
    JSON.parse(Buffer.from(part, "base64url").toString()) as object;
  return {
    header: read(header),
    claims: read(claims),
    isSigned: verify(
      "sha256",
      Buffer.from(`${header}.${claims}`),
      { key: publicKey, dsaEncoding: "ieee-p1363" },
      Buffer.from(signature, "base64url"),
    ),
  };
};

describe("the way to Apple", () => {
  it("sends what Apple asks for", async () => {
    const { heard, origins } = await apple();
    const send = createApns({ credentials, origins, now: () => NOW });
    const outcomes = await send([
      push({ body: '{"aps":{}}' }),
      push({ type: "widgets", token: tokenOf("c"), priority: 10 }),
    ]);

    expect(outcomes).toEqual([{ kind: "sent" }, { kind: "sent" }]);
    const [activity, widgets] = heard.sort((one, other) =>
      one.path < other.path ? -1 : 1,
    );
    expect(activity).toMatchObject({
      path: `/3/device/${tokenOf("b")}`,
      body: '{"aps":{}}',
      headers: {
        ":method": "POST",
        "apns-topic": "app.example.bbvision.push-type.liveactivity",
        "apns-push-type": "liveactivity",
        "apns-priority": "5",
        "apns-expiration": String(NOW / 1000 + 900),
      },
    });
    expect(widgets?.headers).toMatchObject({
      "apns-topic": "app.example.bbvision.push-type.widgets",
      "apns-push-type": "widgets",
      "apns-priority": "10",
    });
    expect(bearerOf(activity?.headers.authorization)).toEqual({
      header: { alg: "ES256", kid: "KEY1234567" },
      claims: { iss: "TEAM123456", iat: NOW / 1000 },
      isSigned: true,
    });
  });

  it("uses one connection for all, and signs anew in time, also after a sleep", async () => {
    const { heard, origins, connections } = await apple();
    let time = NOW;
    const send = createApns({ credentials, origins, now: () => time });
    await send([push(), push(), push()]);
    expect(connections()).toBe(1);
    time += 40 * MINUTE;
    await send([push()]);
    time += 10 * 60 * MINUTE;
    await send([push()]);
    const signedAt = heard.map(
      ({ headers }) =>
        (bearerOf(headers.authorization).claims as { iat: number }).iat,
    );
    expect(signedAt.map((at) => at - NOW / 1000)).toEqual([0, 0, 0, 0, 38_400]);
  });

  it.each([
    [410, "Unregistered", "gone"],
    [400, "BadDeviceToken", "gone"],
    [410, "ExpiredToken", "gone"],
    [429, "TooManyRequests", "later"],
    [503, "ServiceUnavailable", "later"],
    [403, "InvalidProviderToken", "refused"],
    [400, "BadTopic", "refused"],
    [413, "PayloadTooLarge", "refused"],
  ])("takes %i %s as %s", async (status, reason, kind) => {
    const { origins } = await apple(() => ({ status, reason }));
    const send = createApns({ credentials, origins });
    expect(await send([push()])).toEqual([{ kind, reason }]);
  });

  it("gives up on a server that says nothing or isn't there", async () => {
    const silent = await apple(() => null);
    const send = createApns({
      credentials,
      origins: silent.origins,
      patience: 100,
    });
    expect(await send([push()])).toMatchObject([{ kind: "later" }]);
    const nowhere = "http://127.0.0.1:1";
    const lost = createApns({
      credentials,
      origins: { development: nowhere, production: nowhere },
      patience: 500,
    });
    expect(await lost([push(), push()])).toMatchObject([
      { kind: "later" },
      { kind: "later" },
    ]);
  });
});

describe("the push key", () => {
  it("reads it however it was pasted", () => {
    const pem = inPem(privateKey);
    for (const text of [
      pem,
      pem.replace(/\n/gu, " "),
      pem.replace(/\n/gu, "\\n"),
      pem.replace(/-----[^-]*-----/gu, ""),
    ])
      expect(readKey(text).equals(privateKey)).toBe(true);
  });

  it("doesn't repeat what it can't read", () => {
    expect(() => readKey("top secret")).toThrow(/^That isn't a push key/u);
  });
});
