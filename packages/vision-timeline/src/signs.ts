import { baseName, readShell, subcommand } from "./shell.js";

export const SIGNS = [
  "archive",
  "ask",
  "branch",
  "browser",
  "build",
  "changes",
  "checks",
  "claude",
  "cloud",
  "codex",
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
  "slack",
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

const DOING = named({
  archive: "tar unzip zip gzip gunzip ditto",
  browser: "playwright-cli playwright agent-browser open",
  build:
    "xcodebuild xcodegen make cmake ninja tsc tsrs turbo swift swiftc clang gcc cargo go rustc vite esbuild webpack rollup gradle mvn",
  claude: "claude",
  cloud:
    "wrangler cf aws gcloud az vercel netlify fly heroku kubectl terraform",
  codex: "codex",
  container: "docker podman container colima",
  cursor: "cua-driver osascript cliclick",
  database: "sqlite3 psql mysql redis-cli duckdb",
  device: "simctl devicectl xcrun adb",
  edit: "patch apply_patch",
  film: "ffmpeg ffprobe",
  javascript: "node bun deno tsx ts-node",
  key: "codesign spctl openssl security gpg ssh-keygen notarytool age op",
  mail: "sendmail mail himalaya",
  package: "npm pnpm yarn pip pip3 brew uv gem pod rustup mise",
  picture: "sips magick convert montage identify screencapture assetutil cwebp",
  python: "python python3 ipython",
  script: "bash sh zsh dash fish ruby perl php lua",
  server: "ssh scp rsync sftp nc",
  slack: "slack",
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
  [/slack/u, "slack"],
  [/message|post|reply|send/u, "message"],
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

export function doing([name = "", ...words]: string[]): Sign | undefined {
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
  for (const known of readShell(command).pipelines.flat()) {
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
