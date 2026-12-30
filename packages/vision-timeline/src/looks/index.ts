import type { TimelineRow } from "@bb/server-contract";
import type { DisplayLook } from "../display.js";
import { type CallRow, stateOf, wholeCommand } from "../runs.js";
import { readShell, type Shell, subcommand } from "../shell.js";
import { doing } from "../signs.js";
import { addressed, automation, snooze, started, visited } from "./bb.js";
import { commit } from "./git.js";
import { changedOnGitHub, checks, seenOnGitHub } from "./github.js";
import { fetched, openedPages, readWithCurl } from "./pages.js";
import { tests } from "./tests.js";
import { lookOfTool, laterThan } from "./tools.js";

type CommandRow = Extract<CallRow, { workKind: "command" }>;

const HINT =
  /\b(?:bb|gh|git)\b|BB_CLI|test|spec|jest|mocha|ava\b|e2e|coverage|https?:/iu;

function onlyLooks(shell: Shell): boolean {
  return shell.pipelines.flat().every((words) => {
    const [name = "", ...rest] = words;
    if (name === "gh") return subcommand(rest)[0] !== "api";
    return /BB_CLI|^bb$/u.test(name) || doing(words) === undefined;
  });
}

function failedLook(shell: Shell, output: string): DisplayLook | null {
  const look = checks(shell, output) ?? tests(shell, output);
  return look?.kind === "results" && look.failed > 0 ? look : null;
}

function lookOfCommand(row: CommandRow): DisplayLook | null {
  const command = wholeCommand(row.command);
  if (!HINT.test(command)) return null;
  const { state } = stateOf(row);
  const shell = readShell(command);
  const { output } = row;
  if (state === "running") return onlyLooks(shell) ? visited(shell) : null;
  const isWhole = row.outputPreview === undefined;
  if (state === "failed") return isWhole ? failedLook(shell, output) : null;
  if (state !== "done") return null;
  const acted =
    started(shell, command, output) ??
    changedOnGitHub(shell, output) ??
    commit(shell, output) ??
    automation(shell, output, row.startedAt) ??
    addressed(shell, output, shell.pipelines.flat().length === 1) ??
    (isWhole ? tests(shell, output) : null) ??
    snooze(output);
  const known = acted ?? (isWhole ? checks(shell, output) : null);
  if (known !== null) return known;
  const page = openedPages(shell) ?? readWithCurl(shell);
  if (page !== null || !onlyLooks(shell)) return page;
  return visited(shell) ?? seenOnGitHub(shell, output);
}

export function lookOf(
  row: CallRow,
  rows: readonly TimelineRow[],
): DisplayLook | null {
  if (row.workKind === "command") return lookOfCommand(row);
  if (row.workKind === "web-fetch") {
    const { state } = stateOf(row);
    return state === "done" || state === "running"
      ? fetched(row.url, row.prompt)
      : null;
  }
  if (row.workKind !== "tool" || stateOf(row).state !== "done") return null;
  return lookOfTool(row.toolName, row.toolArgs ?? {}, row.output, () =>
    laterThan(rows, row.sourceSeqStart),
  );
}

interface Expected {
  hasLook: boolean;
  threads: string[];
}

const expected = new WeakMap<CallRow, Expected>();

export function expectedLook(row: CallRow): Expected {
  const known = expected.get(row);
  if (known !== undefined) return known;
  const look = lookOf(row, []);
  const found = {
    hasLook: look !== null,
    threads: look?.kind === "threads" ? look.threads.map(({ id }) => id) : [],
  };
  expected.set(row, found);
  return found;
}
