import { z } from "zod";
import { registrationSchema, type Registration } from "./contract.js";

const deviceSchema = registrationSchema.extend({
  heardAt: z.number(),
  startedAt: z.number().nullable(),
  shown: z
    .object({ urgent: z.string(), all: z.string(), at: z.number() })
    .nullable(),
  shownByWidgets: z.object({ gist: z.string(), at: z.number() }).nullable(),
  rung: z.record(z.string(), z.number()).nullable(),
});
export type Device = z.output<typeof deviceSchema>;

export interface KeyValue {
  get<T>(key: string): Promise<T | undefined>;
  set(key: string, value: unknown): Promise<void>;
}

const KEY = "devices";
const FORGOTTEN_AFTER = 30 * 24 * 3_600_000;

export async function openDevices(kv: KeyValue) {
  const devices = new Map<string, Device>();
  for (const stored of z
    .array(z.unknown())
    .catch([])
    .parse(await kv.get(KEY))) {
    const device = deviceSchema.safeParse(stored).data;
    if (device) devices.set(device.device, device);
  }

  let writing = Promise.resolve();
  const save = () => {
    const written = writing.then(() => kv.set(KEY, [...devices.values()]));
    writing = written.catch(() => {});
    return written;
  };

  return {
    all(now: number): Device[] {
      return [...devices.values()].filter(
        ({ heardAt }) => now - heardAt < FORGOTTEN_AFTER,
      );
    },

    async register(registration: Registration, now: number): Promise<void> {
      const known = devices.get(registration.device);
      const isSame = <Key extends keyof Registration>(key: Key) =>
        known?.[key] === registration[key];
      const hasSameActivity = isSame("activity") && isSame("server");
      for (const [id, { heardAt }] of devices)
        if (now - heardAt >= FORGOTTEN_AFTER) devices.delete(id);
      devices.set(registration.device, {
        ...registration,
        heardAt: now,
        startedAt: hasSameActivity ? (known?.startedAt ?? null) : null,
        shown: hasSameActivity ? (known?.shown ?? null) : null,
        rung: hasSameActivity ? (known?.rung ?? null) : null,
        shownByWidgets: isSame("widgets")
          ? (known?.shownByWidgets ?? null)
          : null,
      });
      await save();
    },

    async forget(id: string): Promise<boolean> {
      const wasKnown = devices.delete(id);
      if (wasKnown) await save();
      return wasKnown;
    },

    async change(
      id: string,
      change: (device: Device) => Partial<Device>,
    ): Promise<void> {
      const device = devices.get(id);
      if (!device) return;
      devices.set(id, { ...device, ...change(device) });
      await save();
    },
  };
}
export type Devices = Awaited<ReturnType<typeof openDevices>>;
