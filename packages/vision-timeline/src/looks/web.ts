import type { DisplayLook } from "../display.js";
import { baseName, optionOf, type Shell } from "../shell.js";
import { doing } from "../signs.js";
import { tidy } from "./bb.js";
import { parsed } from "./records.js";

type AnswerLook = Extract<DisplayLook, { kind: "answer" }>;
type DownloadLook = Extract<DisplayLook, { kind: "download" }>;

const MOST_FIELDS = 3;
const LONGEST_VALUE = 60;
const ADDRESS =
  /^(?:https?:\/\/)?(?:[^/@\s]+@)?(?<host>[\w.-]+(?::\d+)?)(?<path>\/[^\s?#]*)?/iu;
const UNKNOWN = /[$`{}*\\]/u;
const HIDDEN = /token|secret|password|key|auth|cookie|session|signature/iu;

function callsCurl(shell: Shell): string[][] {
  return shell.pipelines
    .flat()
    .filter(([name]) => name === "curl" || name === "wget");
}

function addressOf(words: readonly string[]): string | null {
  const known = words.filter((word) =>
    /^https?:\/\/|^(?:localhost|127\.0\.0\.1)(?::\d+)?(?:\/|$)/u.test(word),
  );
  return known.length === 1 ? (known[0] ?? null) : null;
}

function has(words: readonly string[], letter: string, name: string): boolean {
  return words.some(
    (word) =>
      word === name || (/^-[a-zA-Z]+$/u.test(word) && word.includes(letter)),
  );
}

function fieldsOf(output: string): AnswerLook["fields"] {
  const value = parsed(output);
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return [];
  }
  return Object.entries(value)
    .flatMap(([name, field]) => {
      const isPlain = ["string", "number", "boolean"].includes(typeof field);
      const text = isPlain && !HIDDEN.test(name) ? tidy(String(field)) : null;
      return text === null || text.length > LONGEST_VALUE
        ? []
        : [{ name, value: text }];
    })
    .slice(0, MOST_FIELDS);
}

function statusOf(words: readonly string[], output: string): number | null {
  const headers = [...output.matchAll(/^HTTP\/[\d.]+ (\d{3})\b/gmu)];
  const header = headers.at(-1)?.[1];
  if (header !== undefined) return Number(header);
  if (!words.some((word) => word.includes("%{http_code}"))) return null;
  const last = /(?<!\d)([1-5]\d\d)\s*$/u.exec(output)?.[1];
  const isAtEnd = words.some((word) => /%\{http_code\}(?:\\n)?$/u.test(word));
  if (isAtEnd && last !== undefined) return Number(last);
  const codes = output.match(/(?<![\w.:/-])[1-5]\d\d(?![\w.:/-])/gu) ?? [];
  return codes.length === 1 ? Number(codes[0]) : null;
}

export function answer(shell: Shell, output: string): AnswerLook | null {
  const calls = callsCurl(shell);
  const [words] = calls;
  if (words === undefined || calls.length > 1) return null;
  const address = addressOf(words);
  const { host = "", path = "/" } = ADDRESS.exec(address ?? "")?.groups ?? {};
  if (host === "" || UNKNOWN.test(address ?? "")) return null;
  const isOnly = shell.pipelines.every(
    (pipeline) =>
      pipeline.includes(words) ||
      pipeline.every((known) => doing(known) === undefined),
  );
  const status = statusOf(words, output);
  const body = status === null ? output : output.replace(/\s*\d{3}\s*$/u, "");
  const fields = isOnly ? fieldsOf(body) : [];
  if (status === null && fields.length === 0) return null;
  const isSent =
    has(words, "d", "--data") ||
    words.some((word) => /^--(?:json|data-\w+|form)$/u.test(word));
  return {
    kind: "answer",
    host: host.replace(/^www\./u, ""),
    path,
    status,
    method: optionOf(words, "-X", "--request") ?? (isSent ? "POST" : "GET"),
    fields,
  };
}

export function packageFacts(shell: Shell, output: string): AnswerLook | null {
  const calls = shell.pipelines.filter(([words]) => words?.[0] === "npm");
  const [words, ...filters] = calls[0] ?? [];
  if (words === undefined || calls.length > 1) return null;
  if (filters.some(([name = ""]) => !/^(?:cat|head|tail)$/u.test(name))) {
    return null;
  }
  const [verb, name = "", ...fields] = words
    .slice(1)
    .filter((word) => !word.startsWith("-"));
  if (!/^(?:view|info|show)$/u.test(verb ?? "") || UNKNOWN.test(name)) {
    return null;
  }
  const lines = output.trim().split("\n");
  const [field] = fields;
  const single =
    lines.length === 1 ? tidy(lines[0]?.replace(/["']/gu, "") ?? null) : null;
  const known =
    fields.length === 1 &&
    field !== undefined &&
    single !== null &&
    single.length <= LONGEST_VALUE &&
    !/^[[{]/u.test(single)
      ? [{ name: field, value: single }]
      : fieldsOf(output);
  return name === "" || known.length === 0
    ? null
    : {
        kind: "answer",
        host: "npmjs.com",
        path: name,
        status: null,
        method: "GET",
        fields: known,
      };
}

const FAILED = /^curl: \(\d+\)|^wget: |\bERROR \d{3}\b/mu;

export function download(shell: Shell, output: string): DownloadLook | null {
  if (FAILED.test(output)) return null;
  const calls = callsCurl(shell);
  const [words] = calls;
  if (words === undefined || calls.length > 1) return null;
  const address = addressOf(words) ?? "";
  const target =
    optionOf(
      words,
      "-o",
      "--output",
      "-fsSLo",
      "-sSLo",
      "-Lo",
      "-sLo",
      "-so",
    ) ??
    (words.some((word) => /^-[a-zA-Z]*o$/u.test(word))
      ? (words[words.findIndex((word) => /^-[a-zA-Z]*o$/u.test(word)) + 1] ??
        null)
      : null);
  const isKept =
    words[0] === "wget" || has(words, "O", "--remote-name") || target !== null;
  if (!isKept || target === "/dev/null" || target === "-") return null;
  const { host = "", path = "" } = ADDRESS.exec(address)?.groups ?? {};
  const remote = baseName(path);
  const local = baseName(target ?? "");
  const name = [remote, local].find(
    (one) => /\.\w+$/u.test(one) && !UNKNOWN.test(one) && !one.includes("%"),
  );
  return host === "" || UNKNOWN.test(host) || name === undefined
    ? null
    : { kind: "download", name, host: host.replace(/^www\./u, "") };
}
