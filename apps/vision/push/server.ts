import { readFile } from "node:fs/promises";
import { homedir } from "node:os";
import path from "node:path";
import type { BbPluginApi } from "@get-bb/plugin-sdk";
import { z } from "zod";
import {
  APPLE,
  createApns,
  readKey,
  type Environment,
  type Send,
} from "./src/apns.js";
import { rpcContract } from "./src/contract.js";
import { openDevices } from "./src/devices.js";
import { createSender, PACE, type Look } from "./src/sender.js";

const DECISIONS = "decisions";
const SOON = 3_000;
const LOOK_PATIENCE = 20_000;

const queueSchema = z.object({
  entries: z.array(
    z.object({
      id: z.string(),
      kind: z.string(),
      threadId: z.string(),
      projectId: z.string(),
      title: z.string(),
      coordinator: z
        .object({ threadId: z.string(), title: z.string() })
        .nullable(),
      since: z.number(),
      text: z.string(),
      devices: z.array(z.string()).nullish(),
      short: z.string().nullish(),
      options: z.array(z.object({ value: z.string(), label: z.string() })),
      recommended: z.string().nullish(),
      multiSelect: z.boolean(),
      waiting: z.number(),
      questions: z.array(z.unknown()).nullish(),
    }),
  ),
  covers: z
    .array(
      z.object({
        threadId: z.string(),
        hue: z.number(),
        picture: z.string().nullable(),
        createdAt: z.number().optional(),
        languages: z
          .array(z.object({ name: z.string(), share: z.number() }))
          .optional(),
      }),
    )
    .optional(),
  held: z.array(z.object({ sendsAt: z.number() })),
  coordinators: z.object({ working: z.number() }),
  pulls: z
    .object({ open: z.number(), draft: z.number(), failing: z.number() })
    .nullish(),
  issues: z.number().nullish(),
});

const workSchema = z
  .object({ mttr: z.array(z.number().nullable()).optional() })
  .nullish();
const coordinatorsSchema = z.object({
  coordinators: z.array(
    z.object({
      threadId: z.string(),
      isWorking: z.boolean().default(false),
      metrics: workSchema,
      threadStats: workSchema,
    }),
  ),
});

const spans = z.array(z.number());
const workAnswerSchema = z.object({
  work: z
    .object({
      start: z.number(),
      groups: z.array(
        z.object({
          issues: spans,
          pulls: spans,
          dropped: spans,
          threads: spans,
        }),
      ),
    })
    .nullable(),
});

const words = (error: unknown) =>
  error instanceof Error ? error.message : "Something went wrong.";

async function readKeyFile(file: string): Promise<string> {
  const place = file.startsWith("~/")
    ? path.join(homedir(), file.slice(2))
    : file;
  try {
    return await readFile(place, "utf8");
  } catch {
    throw new Error("The push key's file can't be read.");
  }
}

export function visionPush(
  origins: Readonly<Record<Environment, string>> = APPLE,
) {
  return async function plugin(bb: BbPluginApi) {
    const settings = bb.settings.define({
      keyId: { type: "string", label: "Key ID", default: "" },
      teamId: { type: "string", label: "Team ID", default: "" },
      keyFile: {
        type: "string",
        label: "Push key file (.p8)",
        description: "Or paste the key itself below.",
        default: "",
      },
      key: { type: "string", label: "Push key", secret: true },
    });

    const signedSend = async (): Promise<Send> => {
      const { keyId, teamId, keyFile, key } = await settings.get();
      if (!keyId || !teamId || !(key || keyFile))
        throw new Error("Set the key ID, the team ID and the push key.");
      return createApns({
        origins,
        credentials: {
          keyId,
          teamId,
          key: readKey(key || (await readKeyFile(keyFile))),
        },
      });
    };

    let send: Send | null = null;
    try {
      send = await signedSend();
    } catch (error) {
      bb.status.needsConfiguration(words(error));
    }

    const ask = async <Schema extends z.ZodType>(
      method: string,
      outputSchema: Schema,
    ) =>
      bb.sdk.plugins.callRpc({
        pluginId: DECISIONS,
        method,
        input: {},
        outputSchema,
        signal: AbortSignal.timeout(LOOK_PATIENCE),
      });
    let lastWork = { at: -Infinity, work: null as Look["work"] };
    const readWork = async () => {
      if (Date.now() - lastWork.at < PACE.work) return lastWork.work;
      const answer = await ask("listWork", workAnswerSchema).catch(() => null);
      lastWork = { at: Date.now(), work: answer ? answer.work : lastWork.work };
      return lastWork.work;
    };
    const look = async (): Promise<Look> => {
      const [queue, { coordinators }, work] = await Promise.all([
        ask("listQueue", queueSchema),
        ask("listCoordinators", coordinatorsSchema),
        readWork(),
      ]);
      return {
        queue,
        work,
        coordinators: coordinators.map(
          ({ threadId, isWorking, metrics, threadStats }) => ({
            id: threadId,
            isWorking,
            hours: metrics?.mttr ?? threadStats?.mttr ?? [],
          }),
        ),
      };
    };

    const devices = await openDevices(bb.storage.kv);
    const sender = createSender({
      devices,
      look,
      send: async (pushes) => {
        if (!send) throw new Error("There's no push key.");
        return send(pushes);
      },
    });

    let wake: (after: number) => void = () => {};
    const rest = (time: number, signal: AbortSignal) =>
      new Promise<void>((resolve) => {
        let timer = setTimeout(finish, time);
        let endsAt = Date.now() + time;
        function finish() {
          clearTimeout(timer);
          signal.removeEventListener("abort", finish);
          wake = () => {};
          resolve();
        }
        wake = (after) => {
          if (Date.now() + after >= endsAt) return;
          clearTimeout(timer);
          endsAt = Date.now() + after;
          timer = setTimeout(finish, after);
        };
        signal.addEventListener("abort", finish, { once: true });
        if (signal.aborted) finish();
      });

    settings.onChange(() => {
      if (!send) return;
      void signedSend().then(
        (next) => {
          send = next;
          wake(0);
        },
        (error: unknown) => {
          send = null;
          bb.status.needsConfiguration(words(error));
        },
      );
    });

    let lastProblem: string | null = null;
    bb.background.service("sender", {
      async start(signal) {
        while (!signal.aborted) {
          const pause = send ? await sender.round() : PACE.look;
          const { problem } = sender.status();
          if (problem && problem !== lastProblem) bb.log.warn(problem);
          lastProblem = problem;
          await rest(pause, signal);
        }
      },
    });
    bb.events.on("interaction.pending", () => wake(SOON));

    bb.rpc.register(rpcContract, {
      async register(registration) {
        await devices.register(registration, Date.now());
        wake(SOON);
        return { ok: true as const };
      },
      async forget({ device }) {
        return { ok: await devices.forget(device) };
      },
      status() {
        const { lookedAt, problem, sent } = sender.status();
        return {
          lookedAt,
          problem,
          sent,
          devices: devices.all(Date.now()).map((device) => ({
            device: device.device.slice(0, 8),
            environment: device.environment,
            canStart: device.start !== null,
            hasActivity: device.activity !== null,
            hasWidgets: device.widgets !== null,
            heardAt: device.heardAt,
            sentAt: device.shown?.at ?? null,
          })),
        };
      },
    });
  };
}

export default visionPush();
