const LONGEST_SOURCE = 60_000;
const LONGEST_COMMAND = 4000;
const HEREDOC =
  /<<-?\s*(['"]?)([A-Za-z_]\w*)\1([^\n]*)\n([\s\S]*?)(?:\n\s*\2(?=\s*(?:\n|$))|$)/gu;
const REDIRECTION = /\d*[<>]&\d|&>>?/gu;
const LOOP = /\bfor\s+(\w+)\s+in\s+([^;\n]+)/gu;
const MOST_TURNS = 20;
const PART =
  /(?<=^|\s)#[^\n]*|(?<word>(?:'[^']*'|"(?:\\[\s\S]|[^"\\])*"|\$\([^()]*\)|\\[\s\S]|[^\s'"\\;|&()])+)|(?<end>[\n;|&()])/gu;
const ASSIGNMENT = /^\w+\+?=/u;
const WRAPPER_VALUE = /^(?:-.*|\d+[smh]?|\w+=.*)$/u;
const OPTION_WITH_VALUE = /^(?:-[CcRm]|--(?:repo|prefix|dir|filter))$/u;
const PRINTED = /^"?\$\(\s*cat\s+\u0001(\d+)\s*\)"?$/u;
const STDIN = /^\u0001(\d+)$/u;

const KEYWORDS = new Set("if then else elif do while until ! {".split(" "));
const LOOPS = new Set("for select case".split(" "));
const WRAPPERS = new Set(
  "sudo env time nice timeout gtimeout nohup exec command builtin xargs caffeinate stdbuf noglob lockf sandbox-exec npx bunx uvx pnpx".split(
    " ",
  ),
);

export interface Shell {
  pipelines: string[][][];
  heredocs: string[];
  loops: Map<string, string[]>;
}

export function readShell(command: string): Shell {
  const heredocs: string[] = [];
  const text = command
    .slice(0, LONGEST_SOURCE)
    .replace(/\\\n/gu, " ")
    .replace(HEREDOC, (_all, _quote, _end, rest: string, body: string) => {
      heredocs.push(body);
      return ` \u0001${heredocs.length - 1} ${rest}`;
    })
    .replace(REDIRECTION, " ")
    .slice(0, LONGEST_COMMAND);
  const pipelines: string[][][] = [];
  let pipeline: string[][] = [];
  let words: string[] = [];
  let isPiped = false;
  const end = (goesOn: boolean) => {
    if (isPiped && words.length === 0) goesOn = false;
    const known = unwrapped(words);
    if (known.length > 0) pipeline.push(known);
    if (!goesOn && pipeline.length > 0) {
      pipelines.push(pipeline);
      pipeline = [];
    }
    isPiped = goesOn;
    words = [];
  };
  for (const { groups } of text.matchAll(PART)) {
    if (groups?.word !== undefined) {
      words.push(groups.word.replace(/^(['"])(.*)\1$/su, "$2"));
    } else if (groups?.end !== undefined) {
      end(groups.end === "|");
    }
  }
  end(false);
  const loops = new Map<string, string[]>();
  for (const [, name = "", values = ""] of text.matchAll(LOOP)) {
    const isUnsure = loops.has(name) || /[$`*{(]/u.test(values);
    loops.set(
      name,
      isUnsure ? [] : values.trim().split(/\s+/u).slice(0, MOST_TURNS),
    );
  }
  return { pipelines, heredocs, loops };
}

export function eachTurn(
  words: readonly string[],
  { loops }: Shell,
): string[][] {
  for (const [name, values] of loops) {
    const variable = new RegExp(`\\$(?:${name}\\b|\\{${name}\\})`, "gu");
    if (values.length === 0 || !words.some((word) => variable.test(word))) {
      continue;
    }
    return values.map((value) =>
      words.map((word) => word.replace(variable, () => value)),
    );
  }
  return [[...words]];
}

export function baseName(word: string): string {
  return word.slice(word.lastIndexOf("/") + 1);
}

function unwrapped(words: string[]): string[] {
  let rest = words;
  for (;;) {
    const [head, next] = rest;
    if (head === undefined || LOOPS.has(head)) return [];
    const name = baseName(head);
    if (KEYWORDS.has(head) || ASSIGNMENT.test(head)) {
      rest = rest.slice(1);
    } else if (WRAPPERS.has(name)) {
      const start = rest.findIndex(
        (word, place) => place > 0 && !WRAPPER_VALUE.test(word),
      );
      rest = start < 0 ? [] : rest.slice(start);
    } else if (
      (/^(?:pnpm|npm|yarn|bun)$/u.test(name) &&
        /^(?:exec|dlx|x)$/u.test(next ?? "")) ||
      (name === "uv" && next === "run") ||
      (/^python[\d.]*$/u.test(name) && next === "-m")
    ) {
      const start = rest.findIndex(
        (word, place) => place > 1 && !word.startsWith("-"),
      );
      rest = start < 0 ? [] : rest.slice(start);
    } else {
      return [name, ...rest.slice(1)];
    }
  }
}

export function subcommand(words: string[]): string[] {
  let place = 0;
  while (words[place]?.startsWith("-")) {
    place += OPTION_WITH_VALUE.test(words[place] ?? "") ? 2 : 1;
  }
  return words.slice(place);
}

export function optionOf(
  words: readonly string[],
  ...names: string[]
): string | null {
  for (const [place, word] of words.entries()) {
    if (names.includes(word)) return words[place + 1] ?? null;
    const [name = "", ...value] = word.split("=");
    if (value.length > 0 && name.startsWith("--") && names.includes(name)) {
      return value.join("=").replace(/^(['"])(.*)\1$/su, "$2");
    }
  }
  return null;
}

export function literal(word: string | null, shell: Shell): string | null {
  if (word === null) return null;
  const place = (PRINTED.exec(word) ?? STDIN.exec(word))?.[1];
  if (place !== undefined) return shell.heredocs[Number(place)] ?? null;
  if (/[$`\u0001]/u.test(word)) return null;
  return word.replace(/\\(["\\])/gu, "$1");
}

function heredocIn(words: readonly string[], shell: Shell): string | null {
  const word = words.find((candidate) => STDIN.test(candidate));
  return word === undefined ? null : literal(word, shell);
}

function written(file: string, shell: Shell): string | null {
  for (const words of shell.pipelines.flat()) {
    const target = words.findIndex(
      (word, place) =>
        (word === `>${file}` || (word === file && words[place - 1] === ">")) &&
        (words[0] === "cat" || words[0] === "tee"),
    );
    if (target >= 0) return heredocIn(words, shell);
  }
  return null;
}

export function fileText(
  words: readonly string[],
  file: string | null,
  shell: Shell,
): string | null {
  if (file === null) return null;
  if (file !== "-") return written(file, shell);
  const source = words[words.indexOf("<") + 1] ?? null;
  return (
    heredocIn(words, shell) ??
    (words.includes("<") && source !== null ? written(source, shell) : null)
  );
}
