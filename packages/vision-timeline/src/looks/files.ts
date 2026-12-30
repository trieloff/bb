import type { DisplayLook } from "../display.js";
import { baseName, type Shell } from "../shell.js";
import { tidy } from "./bb.js";

type FileLook = Extract<DisplayLook, { kind: "file" }>;

const MOST_LINES = 14;
const LONGEST_LINE = 160;
const NO_TEXT =
  /\.(?:png|jpe?g|gif|webp|heic|pdf|zip|t?gz|mov|mp4|wasm|sqlite|db)$/iu;
const SECRET =
  /(?:^|\/)\.env\b|\.pem$|\.p8$|\.key$|(?:^|\/)(?:id_\w+|credentials|auth\.json|\.netrc|\.npmrc)$/u;

export function file(
  path: string,
  output: string,
  from: number,
): FileLook | null {
  if (NO_TEXT.test(path) || SECRET.test(path) || output.trim() === "") {
    return null;
  }
  const isSkill = baseName(path) === "SKILL.md";
  const head = isSkill ? /^---\n([\s\S]*?)\n---/u.exec(output)?.[1] : undefined;
  const field = (name: string) =>
    tidy(
      new RegExp(`^${name}: *["']?(.+?)["']?$`, "mu").exec(head ?? "")?.[1] ??
        null,
    );
  return {
    kind: "file",
    path,
    skill: isSkill ? (field("name") ?? path.split("/").at(-2) ?? null) : null,
    about: field("description"),
    from,
    others: [],
    lines: output
      .trimEnd()
      .split("\n")
      .slice(0, MOST_LINES)
      .map((line) => line.replaceAll("\t", "  ").slice(0, LONGEST_LINE)),
  };
}

interface Reading {
  path: string;
  from: number;
  most: number;
}

function readingOf(words: readonly string[]): Reading | null {
  const [name, ...rest] = words;
  const [path = "", ...others] = rest.filter(
    (word) => /[./]/u.test(word) && !word.startsWith("-"),
  );
  if (path === "" || others.length > 0 || /[$*`{<>\u0001]/u.test(path)) {
    return null;
  }
  const options = rest.filter((word) => word !== path).join(" ");
  if (name === "cat" && options === "")
    return { path, from: 1, most: Infinity };
  if (name === "head") {
    const most = /^(?:-n ?|-)?(\d*)$/u.exec(options)?.[1];
    return most === undefined
      ? null
      : { path, from: 1, most: Number(most || 10) };
  }
  const range = /^-n (\d+)(?:,(\d+|\$))?p$/u.exec(options);
  if (name !== "sed" || range === null) return null;
  const from = Number(range[1]);
  const to = range[2] === "$" ? Infinity : Number(range[2] ?? from);
  return { path, from, most: to - from + 1 };
}

const SAYS_NOTHING = /^(?:cd|echo|printf|true|export|set)$/u;
const SHORTENS = /^(?:head|cat)$/u;

export function readFile(shell: Shell, output: string): FileLook | null {
  const calls = shell.pipelines.filter(([words]) => words?.[0] !== "cd");
  const readings = calls.flatMap(([words = [], ...filters]) => {
    if (SAYS_NOTHING.test(words[0] ?? "")) return [];
    const isPlain = filters.every(([name = ""]) => SHORTENS.test(name));
    return [isPlain ? readingOf(words) : null];
  });
  const [first] = readings;
  const isFirst = !SAYS_NOTHING.test(calls[0]?.[0]?.[0] ?? "");
  if (!first || !isFirst || readings.includes(null)) return null;
  const text = output.split("\n").slice(0, first.most).join("\n");
  const paths = readings.flatMap((reading) => reading?.path ?? []);
  if (paths.some((path) => SECRET.test(path))) return null;
  const look = file(first.path, text, first.from);
  return look === null
    ? null
    : {
        ...look,
        others: [...new Set(paths)].filter((path) => path !== first.path),
      };
}
