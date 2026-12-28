import type { DisplayLook } from "../display.js";
import {
  fileText,
  literal,
  optionOf,
  type Shell,
  subcommand,
} from "../shell.js";
import { tidy } from "./bb.js";

const MADE = /^\[[^\]\n]+ [0-9a-f]{7,40}\] (.+)$/gmu;
const STAT =
  /^ (\d+) files? changed(?:, (\d+) insertions?\(\+\))?(?:, (\d+) deletions?\(-\))?$/gmu;
const PUSHED =
  /^ (?:[ +*] )?\s*(?:[0-9a-f]{7,}\.{2,3}[0-9a-f]{7,}|\[new branch\])\s+\S+ -> (\S+)/gmu;

export function commit(shell: Shell, output: string): DisplayLook | null {
  const commits = shell.pipelines.flat().filter(([name, ...words]) => {
    const [verb] = subcommand(words);
    return name === "git" && verb === "commit";
  });
  const [words] = commits;
  if (words === undefined) return null;
  const made = [...output.matchAll(MADE)];
  const stats = [...output.matchAll(STAT)];
  const last = made.at(-1);
  const message =
    literal(optionOf(words, "-m", "-am", "-qm", "--message"), shell) ??
    fileText(words, optionOf(words, "-F", "-qF", "--file"), shell);
  const written = message?.trim().split("\n")[0]?.trim() ?? "";
  const subject = last?.[1] ?? written;
  const isProven = made.length + stats.length > 0 || output.includes(subject);
  if (subject === "" || !isProven) return null;
  const stat =
    made.length === 0
      ? stats.length === 1
        ? stats[0]
        : undefined
      : stats.find(({ index }) => index > (last?.index ?? 0));
  return {
    kind: "commit",
    subject: tidy(subject) ?? "",
    files: stat === undefined ? null : Number(stat[1]),
    added: Number(stat?.[2] ?? 0),
    removed: Number(stat?.[3] ?? 0),
    branch: [...output.matchAll(PUSHED)].at(-1)?.[1] ?? null,
  };
}
