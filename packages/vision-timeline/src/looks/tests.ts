import type { DisplayLook } from "../display.js";
import { baseName, type Shell } from "../shell.js";

type Results = Extract<DisplayLook, { kind: "results" }>;
type Counts = Pick<Results, "failed" | "passed" | "skipped">;

const ANSI = /\u001B\[[\d;]*m/gu;
const MOST_FAILURES = 6;
const LONGEST_NAME = 160;
const LONGEST_OUTPUT = 200_000;

const count = (text: string, ...words: string[]) => {
  const found = new RegExp(`(\\d+) (?:${words.join("|")})\\b`, "iu").exec(text);
  return Number(found?.[1] ?? 0);
};

const inWords = (text: string): Counts => ({
  passed: count(text, "passed", "pass"),
  failed: count(text, "failed", "fail", "errors?"),
  skipped: count(text, "skipped", "skip", "ignored", "todo"),
});

const SUMMARIES: readonly [RegExp, (found: RegExpExecArray) => Counts][] = [
  [
    /^ *Tests:? +((?:\d+ \w+(?: \| |, |$| ))+).*$/gmu,
    ([line]) => inWords(line),
  ],
  [
    /^=+ ((?:\d+ \w+,? ?)+)in [\d.]+s.*=+$/gmu,
    ([, words = ""]) => inWords(words),
  ],
  [/^test result: \w+\. .*$/gmu, ([line]) => inWords(line)],
  [
    /^(?:ℹ|#) pass (\d+)\n(?:ℹ|#) fail (\d+)(?:\n(?:ℹ|#) cancelled \d+)?(?:\n(?:ℹ|#) skipped (\d+))?/gmu,
    ([, passed, failed, skipped]) => ({
      passed: Number(passed),
      failed: Number(failed),
      skipped: Number(skipped ?? 0),
    }),
  ],
  [
    /Test run with (\d+) tests?.*? (passed|failed) after [\d.]+ seconds(?: with (\d+) issues?)?/gu,
    ([, all, how, issues]) => {
      const failed = how === "passed" ? 0 : Math.max(1, Number(issues ?? 1));
      return { passed: Math.max(0, Number(all) - failed), failed, skipped: 0 };
    },
  ],
  [
    /^(?: +(\d+) failed\n(?: {4}.*\n)*)?(?: +\d+ (?:flaky|did not run)\n(?: {4}.*\n)*)*(?: +(\d+) skipped\n)?(?: +\d+ did not run\n)? +(\d+) passed \([\d.]+m?s\)$/gmu,
    ([, failed, skipped, passed]) => ({
      passed: Number(passed),
      failed: Number(failed ?? 0),
      skipped: Number(skipped ?? 0),
    }),
  ],
  [
    /^ +(\d+) passing \([\d.]+m?s\)(?:\n +\d+ pending)?(?:\n +(\d+) failing)?/gmu,
    ([, passed, failed]) => ({
      passed: Number(passed),
      failed: Number(failed ?? 0),
      skipped: 0,
    }),
  ],
  [
    /^ *(\d+) pass\n(?: *(\d+) skip\n)? *(\d+) fail$/gmu,
    ([, passed, skipped, failed]) => ({
      passed: Number(passed),
      failed: Number(failed),
      skipped: Number(skipped ?? 0),
    }),
  ],
];

const EXECUTED =
  /Executed (\d+) tests?, with (?:(\d+) tests? skipped and )?(\d+) failures?/gu;

const FAILURE =
  /^(?: *FAIL +(?<vitest>\S+ > .+)|(?: *✖|not ok \d+ -) (?<node>(?!failing tests).+?)(?: \([\d.]+m?s\))?|FAILED (?<pytest>\S+)(?: - .*)?|test (?<cargo>\S+) \.\.\. FAILED|.*Test Case '(?<xctest>[^']+)' failed.*|--- FAIL: (?<go>\S+) .*)$/gmu;

const FILE = /^\S+\.[cm]?[jt]sx?$/u;

function countsIn(output: string): Counts | null {
  for (const [pattern, read] of SUMMARIES) {
    const found = [...output.matchAll(pattern)].map((match) =>
      read(match as unknown as RegExpExecArray),
    );
    const sum = found.reduce(
      (all, one) => ({
        passed: all.passed + one.passed,
        failed: all.failed + one.failed,
        skipped: all.skipped + one.skipped,
      }),
      { passed: 0, failed: 0, skipped: 0 },
    );
    if (sum.passed + sum.failed + sum.skipped > 0) return sum;
  }
  const last = [...output.matchAll(EXECUTED)].at(-1);
  if (last === undefined) return null;
  const [, all, skipped = "0", failed = "0"] = last;
  return {
    passed: Math.max(0, Number(all) - Number(skipped) - Number(failed)),
    failed: Number(failed),
    skipped: Number(skipped),
  };
}

function failuresIn(output: string): string[] {
  const names = [...output.matchAll(FAILURE)].map(({ groups = {} }) =>
    (Object.values(groups).find((name) => name !== undefined) ?? "")
      .trim()
      .slice(0, LONGEST_NAME),
  );
  const cases = names.filter((name) => !FILE.test(name));
  return [...new Set(cases.length > 0 ? cases : names)];
}

const RUNNER = /^(?:vitest|jest|mocha|pytest|ava|playwright|xcodebuild)$/u;
const WITH_SCRIPTS = /^(?:npm|pnpm|yarn|bun|cargo|go|swift|turbo|make)$/u;

function isRun(words: readonly string[]): boolean {
  return words.some(
    (word, place) =>
      word === "--test" ||
      RUNNER.test(baseName(word)) ||
      (WITH_SCRIPTS.test(baseName(word)) &&
        words.slice(place + 1).some((next) => /^(?:t$|test)/u.test(next))),
  );
}

export function tests(shell: Shell, output: string): Results | null {
  if (!shell.pipelines.flat().some(isRun)) return null;
  const plain = output
    .slice(-LONGEST_OUTPUT)
    .replace(ANSI, "")
    .replaceAll("\r\n", "\n");
  const counts = countsIn(plain);
  if (counts === null) return null;
  const names = counts.failed === 0 ? [] : failuresIn(plain);
  return {
    kind: "results",
    of: "tests",
    ...counts,
    running: 0,
    failures: names.slice(0, MOST_FAILURES),
  };
}
