import type { DisplayGitHubItem, DisplayLook } from "../display.js";
import {
  eachTurn,
  literal,
  optionOf,
  type Shell,
  subcommand,
} from "../shell.js";
import { tidy } from "./bb.js";
import { type Known, records } from "./records.js";

type GitHubLook = Extract<DisplayLook, { kind: "github" }>;
type Did = GitHubLook["did"];

const ADDRESS =
  /https:\/\/github\.com\/([\w.-]+\/[\w.-]+)\/(pull|issues)\/(\d+)/gu;
const TROUBLE =
  /^(?:GraphQL:|error\b|fatal:|X |failed\b|could not |HTTP [45]|no pull requests)|not mergeable|prohibits the merge|cannot be merged/imu;
const REPO = /^[\w.-]+\/[\w.-]+$/u;
const UNDOES = ["--help", "--undo", "--disable-auto"];
const MERGED =
  /(?:Merged|Squashed and merged|Rebased and merged) pull request|^"?MERGED\b|"MERGED"/mu;
const QUEUED =
  /queued to merge|merge queue|will be (?:automatically )?merged|auto-merge/iu;
const VERBS: Record<string, Did> = {
  create: "opened",
  merge: "merged",
  ready: "ready",
  close: "closed",
  comment: "commented",
  view: "seen",
};
const PARTS_SEEN = ["checks", "diff"];
const ORDER: readonly Did[] = [
  "merged",
  "queued",
  "sent",
  "opened",
  "ready",
  "closed",
  "commented",
];

interface Verb {
  did: Did;
  item: Omit<DisplayGitHubItem, "number"> & { number: number | null };
  words: string[];
}

function addressesIn(text: string): (DisplayGitHubItem & { repo: string })[] {
  return [...text.matchAll(ADDRESS)].map(
    ([, repo = "", sort, number = ""]) => ({
      sort: sort === "pull" ? "pull" : "issue",
      number: Number(number),
      repo,
      title: null,
    }),
  );
}

function verbsOf(shell: Shell, withParts = false): Verb[] {
  const calls = shell.pipelines.flat();
  const turns = calls.flatMap((words) => eachTurn(words, shell));
  return turns.flatMap(([name, ...words]): Verb[] => {
    if (name !== "gh") return [];
    const [group, verb = "", ...rest] = subcommand(words);
    if (group !== "pr" && group !== "issue") return [];
    const did =
      VERBS[verb] ??
      (withParts && PARTS_SEEN.includes(verb) ? "seen" : undefined);
    if (did === undefined || rest.some((word) => UNDOES.includes(word))) {
      return [];
    }
    const asked = rest.find((word) => /^#?\d+$|^https:/u.test(word)) ?? "";
    const [address] = addressesIn(asked);
    const repo = optionOf(words, "-R", "--repo");
    const number = Number(asked.replace("#", ""));
    return [
      {
        did,
        words: rest,
        item: {
          sort: group === "pr" ? "pull" : "issue",
          number: address?.number ?? (number > 0 ? number : null),
          repo:
            address?.repo ?? (repo !== null && REPO.test(repo) ? repo : null),
          title: tidy(literal(optionOf(rest, "--title", "-t"), shell)),
        },
      },
    ];
  });
}

const ONLY = 0;

function titlesIn(output: string): Map<number, string> {
  const titles = new Map<number, string>();
  for (const line of output.split("\n")) {
    if (!line.startsWith("{") || !line.endsWith("}")) continue;
    try {
      const { number, title } = JSON.parse(line) as Record<string, unknown>;
      if (typeof title === "string") {
        titles.set(typeof number === "number" ? number : ONLY, title);
      }
    } catch {
      continue;
    }
  }
  const title = /^title:\t(.+)$/mu.exec(output)?.[1];
  const number = /^number:\t(\d+)$/mu.exec(output)?.[1];
  if (title && number) titles.set(Number(number), title);
  return titles;
}

export function folderOf(shell: Shell): string | null {
  const paths = shell.pipelines
    .flat()
    .flatMap(([name, path]) => (name === "cd" && path ? [path] : []));
  if (/[$`]/u.test(paths.at(-1) ?? "")) return null;
  return paths.at(-1)?.replace(/\/+$/u, "").split("/").at(-1) ?? null;
}

function gathered(
  did: Did,
  verbs: readonly Verb[],
  output: string,
  folder: string | null,
): GitHubLook | null {
  const addresses = addressesIn(output);
  const titles = titlesIn(output);
  const items = new Map<string, DisplayGitHubItem>();
  for (const { item } of verbs) {
    const { number, sort } = item;
    if (number === null) continue;
    const address = addresses.find(
      (known) => known.number === number && known.sort === sort,
    );
    items.set(`${sort}${item.repo ?? ""}${number}`, {
      sort,
      number,
      repo: item.repo ?? address?.repo ?? null,
      title:
        titles.get(number) ??
        (verbs.length === 1 ? titles.get(ONLY) : null) ??
        null,
    });
  }
  const found = [...items.values()];
  return found.length === 0
    ? null
    : { kind: "github", did, items: found, folder };
}

function opened(verbs: readonly Verb[], output: string): GitHubLook | null {
  const addresses = [
    ...output.matchAll(/^https:\/\/github\.com\/\S+\/(?:pull|issues)\/\d+$/gmu),
  ].flatMap(([line]) => addressesIn(line));
  const items = verbs.flatMap(({ item }) => {
    const index = addresses.findIndex(
      ({ sort, repo }) =>
        sort === item.sort && (item.repo === null || item.repo === repo),
    );
    const [address] = index < 0 ? [] : addresses.splice(index, 1);
    return address === undefined ? [] : [{ ...address, title: item.title }];
  });
  return items.length === 0
    ? null
    : { kind: "github", did: "opened", items, folder: null };
}

function outcome({ did, item, words }: Verb, output: string): Did {
  if (did !== "merged") return did;
  if (QUEUED.test(output) || words.includes("--auto")) return "queued";
  const isThere =
    MERGED.test(output) ||
    output.includes(`Merge pull request #${item.number} `);
  return isThere ? "merged" : "sent";
}

export function changedOnGitHub(
  shell: Shell,
  output: string,
): GitHubLook | null {
  if (TROUBLE.test(output)) return null;
  const verbs = verbsOf(shell).filter(({ did }) => did !== "seen");
  for (const did of ORDER) {
    const own = verbs.filter((verb) => outcome(verb, output) === did);
    if (own.length === 0) continue;
    const look =
      did === "opened"
        ? opened(own, output)
        : gathered(did, own, output, folderOf(shell));
    if (look !== null) return look;
  }
  return null;
}

export function seenOnGitHub(
  shell: Shell,
  output: string,
  withParts = false,
): GitHubLook | null {
  if (TROUBLE.test(output)) return null;
  return gathered(
    "seen",
    verbsOf(shell, withParts).filter(({ did }) => did === "seen"),
    output,
    folderOf(shell),
  );
}

const MOST_LISTED = 30;

interface Listing {
  sort: DisplayGitHubItem["sort"];
  repo: string | null;
  isByNumber: boolean;
  isSearch: boolean;
}

function listings(shell: Shell): Listing[] {
  return shell.pipelines.flat().flatMap(([name, ...words]) => {
    if (name !== "gh") return [];
    const [group = "", verb = ""] = subcommand(words);
    const what = group === "search" ? verb : verb === "list" ? group : "";
    if (!/^(?:prs?|issues?)$/u.test(what)) return [];
    const repo = optionOf(words, "-R", "--repo");
    return [
      {
        sort: what.startsWith("pr") ? "pull" : "issue",
        repo: repo !== null && REPO.test(repo) ? repo : null,
        isByNumber: words.some((word) => word.includes(".number")),
        isSearch: group === "search",
      },
    ];
  });
}

function listedIn(line: string): Pick<DisplayGitHubItem, "number" | "title"> {
  const [first = "", ...cells] = line.split("\t");
  const title = cells
    .filter((cell) => /\p{L}{2,}.* /u.test(cell))
    .sort((one, other) => other.length - one.length)[0];
  return {
    number: Number(/^#?(\d{1,6})\b/u.exec(first)?.[1] ?? 0),
    title: tidy(title ?? null),
  };
}

const FOUND = /^(?<repo>[\w.-]+\/[\w.-]+)\t(?<rest>#?\d{1,6}\t.*)$/u;

function repoOf({ url, repository }: Known): string | null {
  const [address] = typeof url === "string" ? addressesIn(url) : [];
  if (address !== undefined) return address.repo;
  const name =
    typeof repository === "object" && repository !== null
      ? (repository as Known).nameWithOwner
      : null;
  return typeof name === "string" && REPO.test(name) ? name : null;
}

export function listed(
  shell: Shell,
  output: string,
  isAlone: boolean,
): GitHubLook | null {
  const lists = listings(shell);
  const [list] = lists;
  if (list === undefined || lists.some(({ sort }) => sort !== list.sort)) {
    return null;
  }
  const { sort } = list;
  const repo = lists.every((one) => one.repo === list.repo) ? list.repo : null;
  const known = records(output).flatMap((record): DisplayGitHubItem[] => {
    const { number, title } = record;
    if (typeof number !== "number") return [];
    return [
      {
        sort,
        number,
        repo: repoOf(record) ?? repo,
        title: typeof title === "string" ? tidy(title) : null,
      },
    ];
  });
  const lines = output.split("\n").flatMap((line): DisplayGitHubItem[] => {
    const found = FOUND.exec(line)?.groups;
    if (list.isSearch && found !== undefined) {
      const { repo: own = null, rest = "" } = found;
      return [{ sort, repo: own, ...listedIn(rest) }];
    }
    const isItem =
      /^#?\d{1,6}\t/u.test(line) ||
      ((isAlone || list.isByNumber) && /^#?\d{1,6}(?=[ |])/u.test(line));
    return isItem ? [{ sort, repo, ...listedIn(line) }] : [];
  });
  const items = new Map(
    (known.length > 0 ? known : lines).map((item) => [
      `${item.repo ?? ""}#${item.number}`,
      item,
    ]),
  );
  const isAcross = lists.some((one) => one.isSearch || one.repo !== list.repo);
  const isUnsure =
    isAcross && [...items.values()].some((item) => item.repo === null);
  return items.size === 0 || isUnsure
    ? null
    : {
        kind: "github",
        did: "listed",
        items: [...items.values()].slice(0, MOST_LISTED),
        folder: folderOf(shell),
      };
}

const CHECK =
  /^(.+?)\t(pass|fail|pending|skipping|cancel)\t(?:[\dhms]+|0)\t(?:https:\/\/\S*)?(?:\t.*)?$/gmu;
const COUNT = /^\s*(\d+)\s+(pass|fail|pending|skipping|cancel)\s*$/gmu;
const NARROWS = new Set("head tail grep rg egrep awk sed cut jq".split(" "));

function isHarmless(words: readonly string[], rows: number): boolean {
  const [name = "", ...rest] = words;
  if (!NARROWS.has(name)) return true;
  if (name === "head" || name === "tail") {
    const most = /^-?n?(\d+)$/u.exec(rest.at(-1) ?? "")?.[1];
    return rest.length <= 2 && rows < Number(most ?? 10);
  }
  const isGrep = name.endsWith("grep");
  return (
    isGrep && rest[0] === "-v" && rest.length === 2 && rest[1] === "skipping"
  );
}

export function checks(shell: Shell, output: string): DisplayLook | null {
  const asked = shell.pipelines.filter((pipeline) =>
    pipeline.some(([name, ...words]) => {
      const [group, verb] = subcommand(words);
      return name === "gh" && group === "pr" && verb === "checks";
    }),
  );
  const [pipeline] = asked;
  if (pipeline === undefined || asked.length > 1) return null;
  const counts = { pass: 0, fail: 0, pending: 0, skipping: 0, cancel: 0 };
  type State = keyof typeof counts;
  const failures: string[] = [];
  const sums = [...output.matchAll(COUNT)];
  const isCounted = pipeline.some(([name]) => name === "uniq");
  if (isCounted) {
    for (const [, count, state] of sums)
      counts[state as State] += Number(count);
  } else {
    const rows = [...output.matchAll(CHECK)];
    if (!pipeline.every((words) => isHarmless(words, rows.length))) return null;
    for (const [, name = "", state] of rows) {
      counts[state as State] += 1;
      if (state === "fail") failures.push(name);
    }
  }
  const total = Object.values(counts).reduce((sum, count) => sum + count, 0);
  return total === 0
    ? null
    : {
        kind: "results",
        of: "checks",
        passed: counts.pass,
        failed: counts.fail + counts.cancel,
        running: counts.pending,
        skipped: counts.skipping,
        failures,
      };
}
