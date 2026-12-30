import { defineRpcContract } from "@get-bb/plugin-sdk";
import { z } from "zod";

const token = z.string().regex(/^[0-9a-f]{32,512}$/u, "Not a push token");

export const registrationSchema = z
  .object({
    device: z.string().regex(/^[\w-]{8,64}$/u),
    app: z
      .string()
      .max(155)
      .regex(/^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$/u),
    environment: z.enum(["development", "production"]),
    server: z.string().min(1).max(200),
    kind: z.enum(["iphone", "ipad", "mac", "vision"]).optional(),
    start: token.nullable(),
    activity: token.nullable(),
    widgets: token.nullable(),
  })
  .strict();
export type Registration = z.output<typeof registrationSchema>;

export const rpcContract = defineRpcContract({
  register: {
    input: registrationSchema,
    output: z.object({ ok: z.literal(true) }),
  },
  forget: {
    input: registrationSchema.pick({ device: true }),
    output: z.object({ ok: z.boolean() }),
  },
  status: {
    input: z.null(),
    output: z.object({
      lookedAt: z.number().nullable(),
      problem: z.string().nullable(),
      sent: z.object({
        since: z.number(),
        silent: z.number(),
        aloud: z.number(),
        widgets: z.number(),
      }),
      devices: z.array(
        z.object({
          device: z.string(),
          environment: registrationSchema.shape.environment,
          canStart: z.boolean(),
          hasActivity: z.boolean(),
          hasWidgets: z.boolean(),
          heardAt: z.number(),
          sentAt: z.number().nullable(),
        }),
      ),
    }),
  },
});
