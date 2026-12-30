import type { JsonValue } from "@bb/domain";
import type { DisplayLook } from "../display.js";
import { parsed } from "./records.js";

export type Arguments = Record<string, JsonValue>;

const HIDDEN = "••••••••";
const DID = {
  get_secret: "read",
  set_secret: "saved",
  delete_secret: "deleted",
} as const;

export const textOf = (value: JsonValue | undefined) =>
  typeof value === "string" && value.trim() !== "" ? value.trim() : null;

export function ownName(toolName: string): string {
  return toolName.split(/__|:/u).at(-1) ?? toolName;
}

function isArguments(value: unknown): value is Arguments {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function calledTool(
  toolName: string,
  args: Arguments,
): { name: string; args: Arguments } | null {
  if (ownName(toolName) !== "bb_mcp_call_tool") return null;
  const name = textOf(args.name) ?? textOf(args.tool);
  const given = textOf(args.arguments);
  const inner = given === null ? args.arguments : parsed(given);
  return name === null ? null : { name, args: isArguments(inner) ? inner : {} };
}

function didOf(name: string): (typeof DID)[keyof typeof DID] | null {
  const own = ownName(name);
  return own in DID ? DID[own as keyof typeof DID] : null;
}

export function secret(
  toolName: string,
  args: Arguments,
  output: string,
): DisplayLook | null {
  const did = didOf(toolName);
  const name = textOf(args.name) ?? textOf(args.key);
  const isFailed = /^(?:error|failed|not found|no secret)/iu.test(output);
  return did === null || name === null || isFailed
    ? null
    : { kind: "secret", did, name, vault: textOf(args.repo) };
}

export function withoutSecret(
  toolName: string,
  args: Arguments,
  output: string,
): { args: Arguments; output: string } {
  const called = calledTool(toolName, args);
  if (didOf(called?.name ?? toolName) === null) return { args, output };
  const hide = (known: Arguments): Arguments =>
    "value" in known ? { ...known, value: HIDDEN } : known;
  return {
    args:
      called === null ? hide(args) : { ...args, arguments: hide(called.args) },
    output: output.trim() === "" ? output : HIDDEN,
  };
}
