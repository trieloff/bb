export const SIGNS = [
  "archive",
  "ask",
  "branch",
  "browser",
  "build",
  "changes",
  "checks",
  "cloud",
  "container",
  "coordinators",
  "copy",
  "cursor",
  "database",
  "device",
  "edit",
  "fetch",
  "film",
  "folder",
  "github",
  "history",
  "inbox",
  "issue",
  "javascript",
  "key",
  "later",
  "list",
  "machine",
  "mail",
  "merge",
  "message",
  "number",
  "package",
  "picture",
  "pull",
  "push",
  "python",
  "read",
  "release",
  "script",
  "search",
  "server",
  "sound",
  "stop",
  "table",
  "test",
  "threads",
  "tidy",
  "time",
  "trash",
  "wait",
  "web",
] as const;
export type Sign = (typeof SIGNS)[number];

const LONGEST_COMMAND = 4000;
const HEREDOC =
  /<<-?\s*(['"]?)([A-Za-z_]\w*)\1([^\n]*)\n[\s\S]*?(?:\n\s*\2(?=\s*(?:\n|$))|$)/gu;
const REDIRECTION = /\d*[<>]&\d|&>>?/gu;
const PART =
  /(?<=^|\s)#[^\n]*|(?<word>(?:'[^']*'|"(?:\\[\s\S]|[^"\\])*"|\$\([^()]*\)|\\[\s\S]|[^\s'"\\;|&()])+)|(?<end>[\n;|&()])/gu;
const ASSIGNMENT = /^\w+\+?=/u;
const WRAPPER_VALUE = /^(?:-.*|\d+[smh]?|\w+=.*)$/u;
const OPTION_WITH_VALUE = /^(?:-[CcRm]|--(?:repo|prefix|dir|filter))$/u;

const KEYWORDS = new Set("if then else elif do while until ! {".split(" "));
const LOOPS = new Set("for select case".split(" "));
const WRAPPERS = new Set(
  "sudo env time nice timeout gtimeout nohup exec command builtin xargs caffeinate stdbuf noglob lockf sandbox-exec npx bunx uvx pnpx".split(
    " ",
  ),
);

const DOING = named({
  archive: "tar unzip zip gzip gunzip ditto",
  browser: "playwright-cli playwright agent-browser open",
  build:
    "xcodebuild xcodegen make cmake ninja tsc tsrs turbo swift swiftc clang gcc cargo go rustc vite esbuild webpack rollup gradle mvn",
  cloud:
    "wrangler cf aws gcloud az vercel netlify fly heroku kubectl terraform",
  container: "docker podman container colima",
  cursor: "cua-driver osascript cliclick",
  database: "sqlite3 psql mysql redis-cli duckdb",
  device: "simctl devicectl xcrun adb",
  edit: "patch apply_patch",
  film: "ffmpeg ffprobe",
  javascript: "node bun deno tsx ts-node",
  key: "codesign spctl openssl security gpg ssh-keygen notarytool age op",
  mail: "sendmail mail himalaya",
  message: "slack",
  package: "npm pnpm yarn pip pip3 brew uv gem pod rustup mise",
  picture: "sips magick convert montage identify screencapture assetutil cwebp",
  python: "python python3 ipython",
  script: "bash sh zsh dash fish ruby perl php lua",
  server: "ssh scp rsync sftp nc",
  sound: "say afplay",
  test: "vitest jest mocha pytest ava xcresulttool c8 nyc",
  threads: "bb",
  tidy: "biome eslint oxlint oxfmt prettier shellcheck actionlint gofmt ruff black rustfmt swift-format swiftlint lefthook stylelint",
  web: "curl wget http xh",
});
const LOOKING = named({
  changes: "diff cmp comm colordiff",
  copy: "cp mv ln install",
  list: "ls tree du find fd",
  machine: "ps top uptime df sysctl lsof vm_stat free pgrep sw_vers uname",
  number: "wc shasum sha256sum md5 md5sum base64 uuidgen",
  read: "cat sed head tail less more bat strings file stat plutil PlistBuddy",
  search: "grep rg ag ugrep egrep zgrep which type whereis",
  stop: "kill pkill killall",
  table: "jq yq awk sort uniq cut column tr paste",
  trash: "rm rmdir trash",
});
const PASSING = named({
  folder: "mkdir touch mktemp",
  time: "date cal",
  wait: "sleep wait",
});

const GIT = named({
  changes: "diff show apply difftool",
  fetch: "fetch pull clone ls-remote",
  history: "log reflog blame shortlog",
  merge: "merge rebase cherry-pick merge-tree merge-base",
  push: "push",
  release: "tag",
  search: "grep",
});
const GITHUB = named({
  checks: "run workflow",
  issue: "issue",
  key: "secret auth",
  pull: "pr",
  release: "release",
  search: "search",
});
const XCRUN = named({
  build: "swift swiftc clang actool",
  test: "xcresulttool",
  tidy: "swift-format swiftformat",
});
const SCRIPT_NAMES: readonly [RegExp, Sign][] = [
  [/test|spec|e2e|coverage/u, "test"],
  [/lint|format|fmt|clippy|vet|check|tidy/u, "tidy"],
  [/build|compile|bundle|type/u, "build"],
];
const TOOL_NAMES: readonly [RegExp, Sign][] = [
  [/snooze/u, "later"],
  [/coordinator/u, "coordinators"],
  [/decision/u, "inbox"],
  [/(?:^|_)ask|question/u, "ask"],
  [/secret|vault|credential/u, "key"],
  [/pull_request|_pr(?:_|$)/u, "pull"],
  [/issue/u, "issue"],
  [/workflow|check_run/u, "checks"],
  [/commit|branch/u, "branch"],
  [/image|photo|screenshot/u, "picture"],
  [/mail/u, "mail"],
  [/calendar|schedule|cron|wake|monitor/u, "time"],
  [/stop|(?:^|_)kill|cancel/u, "stop"],
  [/search|find|query|grep|glob/u, "search"],
  [/browser|navigate|page/u, "browser"],
  [/click|drag|scroll|window|cursor|cua/u, "cursor"],
  [/thread|agent/u, "threads"],
  [/message|slack|post|reply|send/u, "message"],
  [/extract|fetch_url|web|crawl/u, "web"],
  [/delete|remove/u, "trash"],
  [/write|edit|update|create|set_/u, "edit"],
  [/list/u, "list"],
  [/read|get|fetch|view/u, "read"],
  [/python/u, "python"],
  [/codemode|repl|(?:^|_)js(?:_|$)/u, "javascript"],
  [/bash|shell|exec/u, "script"],
];

function named(groups: Partial<Record<Sign, string>>): Map<string, Sign> {
  return new Map(
    SIGNS.flatMap((sign) =>
      (groups[sign]?.split(" ") ?? []).map((name) => [name, sign] as const),
    ),
  );
}

function match(
  names: readonly [RegExp, Sign][],
  name: string,
): Sign | undefined {
  return names.find(([pattern]) => pattern.test(name))?.[1];
}

function simpleCommands(command: string): string[][] {
  const text = command
    .slice(0, LONGEST_COMMAND)
    .replace(/\\\n/gu, " ")
    .replace(HEREDOC, "$3")
    .replace(REDIRECTION, " ");
  const commands: string[][] = [[]];
  for (const { groups } of text.matchAll(PART)) {
    if (groups?.word !== undefined) {
      commands.at(-1)?.push(groups.word.replace(/^(['"])(.*)\1$/su, "$2"));
    } else if (groups?.end !== undefined) {
      commands.push([]);
    }
  }
  return commands;
}

function baseName(word: string): string {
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

function subcommand(words: string[]): string[] {
  let place = 0;
  while (words[place]?.startsWith("-")) {
    place += OPTION_WITH_VALUE.test(words[place] ?? "") ? 2 : 1;
  }
  return words.slice(place);
}

function doing([name = "", ...words]: string[]): Sign | undefined {
  const [first = "", second = ""] = subcommand(words);
  switch (name) {
    case "git":
      return GIT.get(first) ?? "branch";
    case "gh":
      return GITHUB.get(first) ?? "github";
    case "xcrun":
      return XCRUN.get(first) ?? "device";
    case "bb":
      return match([[/automation/u, "time"]], first) ?? "threads";
    case "node":
      return words.includes("--test") || /test/u.test(baseName(first))
        ? "test"
        : "javascript";
    case "npm":
    case "pnpm":
    case "yarn":
    case "bun":
    case "turbo": {
      const script = first === "run" ? second : first;
      return match(SCRIPT_NAMES, script) ?? DOING.get(name);
    }
    case "cargo":
    case "go":
    case "swift":
      return match(SCRIPT_NAMES, first) ?? "build";
    case "sed":
      return words.some((word) => /^-(?:i|[a-z]*i$)/u.test(word))
        ? "edit"
        : undefined;
  }
  if (/\.(?:sh|bash|zsh)$/u.test(name)) {
    return match(SCRIPT_NAMES, name) ?? "script";
  }
  return DOING.get(name.replace(/^(python|pip)[\d.]+$/u, "$1"));
}

export function signOfCommand(command: string): Sign | null {
  let looking: Sign | undefined;
  let passing: Sign | undefined;
  for (const words of simpleCommands(command)) {
    const known = unwrapped(words);
    const sign = doing(known);
    if (sign !== undefined) return sign;
    const [name = ""] = known;
    looking ??= LOOKING.get(name);
    passing ??= PASSING.get(name);
  }
  return looking ?? passing ?? null;
}

export function signOfTool(name: string): Sign | null {
  const plain = name.replace(/([a-z])([A-Z])/gu, "$1_$2").toLowerCase();
  const own = plain.slice(plain.lastIndexOf("__") + 1).replace(/^_/u, "");
  return match(TOOL_NAMES, own) ?? null;
}
