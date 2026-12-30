import type { DisplayLook } from "../display.js";
import { baseName, type Shell } from "../shell.js";
import { tidy } from "./bb.js";

type Build = Extract<DisplayLook, { kind: "build" }>;

const ANSI = /\u001B\[[\d;]*m/gu;
const MOST_PROBLEMS = 4;
const TYPES = /^(?:tsc|tsc6|tsrs|vue-tsc|pyright|mypy)$|^type-?check$/u;
const LINT =
  /^(?:oxlint|biome|eslint|swiftlint|clippy|ruff|shellcheck|actionlint|stylelint)$|^lint(?:$|:)/u;
const BUILD =
  /^(?:xcodebuild|swiftc|clang|gcc|vite|webpack|esbuild)$|^build(?:$|:)/u;
const WITH_VERBS = /^(?:npm|pnpm|yarn|bun|cargo|swift|go|turbo|make|gradle)$/u;
const ONLY_ASKS = /^(?:-version|-showBuildSettings|-list|--version|--help)$/u;

function subjectOf(words: readonly string[]): Build["of"] | null {
  if (words.some((word) => ONLY_ASKS.test(word))) return null;
  const [name = ""] = words;
  const known = WITH_VERBS.test(name)
    ? words.filter((word) => !word.startsWith("-")).slice(1, 3)
    : [baseName(name)];
  for (const word of known) {
    if (TYPES.test(word) || (name === "cargo" && word === "check"))
      return "types";
    if (LINT.test(word)) return "lint";
    if (BUILD.test(word)) return "build";
  }
  return null;
}

const PROBLEM =
  /^(?<path>[^\s:(][^:(\n]*)(?:\((?<line>\d+),\d+\)|:(?<row>\d+)(?::\d+)?)(?::| -)? (?:fatal )?(?<sort>error|warning)(?: \w+\d+| \[[^\]]+\])?: (?<text>.+)$/gmu;
const RUST =
  /^(?<sort>error|warning)(?:\[\w+\])?: (?<text>.+)\n +--> (?<path>[^:\n]+):(?<line>\d+):\d+$/gmu;
const SUCCESS =
  /^\*\* (?:BUILD|TEST BUILD) SUCCEEDED \*\*|^ *Finished `?\w+|^Build complete!|^✓ built in|^Checked \d+ files? in|^Found 0 (?:warnings and 0 )?errors\b|^ Tasks: +(\d+) successful, \1 total/mu;
const LINTED =
  /^(?<path>[^\s:]+):(?<line>\d+):\d+ (?:lint|parse|assist|syntax)\S*.*\n+ +(?<mark>[×!]) (?<text>.+)$/gmu;
const FAILURE =
  /^\*\* (?:BUILD|TEST BUILD) FAILED \*\*|Some errors were emitted while/mu;
const FOUND =
  /^Found (?:(?<warnings>\d+) warnings? and )?(?<errors>\d+) errors?\b/mu;

export function build(
  shell: Shell,
  output: string,
  isAlone: boolean,
  hasFailed: boolean,
): Build | null {
  const subjects = shell.pipelines
    .flat()
    .flatMap((words) => subjectOf(words) ?? []);
  const [of] = subjects;
  if (of === undefined) return null;
  const plain = output.replace(ANSI, "");
  const found = [PROBLEM, RUST, LINTED]
    .flatMap((pattern) =>
      [...plain.matchAll(pattern)].map(({ groups = {} }) => ({
        isError: groups.sort === "error" || groups.mark === "×",
        place: `${baseName(groups.path ?? "")}:${groups.line ?? groups.row}`,
        text: tidy(groups.text ?? null) ?? "",
      })),
    )
    .filter(({ text }) => !text.startsWith("-["));
  const problems = [
    ...new Map(found.map((one) => [`${one.place} ${one.text}`, one])).values(),
  ];
  const errors = problems.filter(({ isError }) => isError);
  const isShown = shell.pipelines.every((pipeline) =>
    pipeline
      .slice(1)
      .every(([filter = ""]) =>
        ["cat", "tee", "head", "tail"].includes(filter),
      ),
  );
  const isSilent =
    isAlone && isShown && !hasFailed && of === "types" && plain.trim() === "";
  const sums = FOUND.exec(plain)?.groups;
  const errorCount = Math.max(errors.length, Number(sums?.errors ?? 0));
  const isFailed = errorCount > 0 || FAILURE.test(plain);
  const isKnown =
    problems.length > 0 ||
    sums !== undefined ||
    isFailed ||
    (!hasFailed && SUCCESS.test(plain));
  if (!isKnown && !isSilent) return null;
  return {
    kind: "build",
    of,
    isFailed: isFailed || hasFailed,
    errors: errorCount,
    warnings: Math.max(
      problems.length - errors.length,
      Number(sums?.warnings ?? 0),
    ),
    problems: [...errors, ...problems.filter(({ isError }) => !isError)]
      .slice(0, MOST_PROBLEMS)
      .map(({ place, text }) => ({ place, text })),
  };
}
