import type { DisplayLook } from "../display.js";
import { type Shell, subcommand } from "../shell.js";
import { doing } from "../signs.js";
import { tidy } from "./bb.js";

type PageLook = Extract<DisplayLook, { kind: "page" }>;

const MOST_PAGES = 8;
const ADDRESS =
  /^https?:\/\/(?<host>[a-z0-9-]+(?:\.[a-z0-9-]+)+)(?::\d+)?(?<path>\/[^\s?#]*)?(?:\?(?<query>[^\s#]*))?(?:#\S*)?$/iu;
const UNFINISHED = /[$`{}<>\\"'*|]/u;
const PRIVATE =
  /^[\d.]+$|\.(?:local|localhost|internal|test|getbb\.app|lan)$/iu;
const ONCE =
  /token|secret|signature|password|invite|ticket|^(?:code|key|sig|auth|otp)$/iu;
const RAW =
  /^https:\/\/raw\.githubusercontent\.com\/([\w.-]+)\/([\w.-]+)\/(?:refs\/(?:heads|tags)\/)?([^/]+)\/([^?#]+)$/u;

export function publicPage(address: string): string | null {
  if (UNFINISHED.test(address)) return null;
  const { host = "", query = "" } = ADDRESS.exec(address)?.groups ?? {};
  if (host === "" || PRIVATE.test(host)) return null;
  const names = query.split("&").map((part) => part.split("=")[0] ?? "");
  if (names.some((name) => ONCE.test(name))) return null;
  const [, owner, repo, ref, path] = RAW.exec(address) ?? [];
  return path === undefined
    ? address.replace(/#.*$/u, "")
    : `https://github.com/${owner}/${repo}/blob/${ref}/${path}`;
}

function plainTitle(line: string | undefined): string | null {
  return tidy(
    line
      ?.replace(/!\[[^\]]*\]\([^)]*\)/gu, "")
      .replace(/\[([^\]]*)\]\([^)]*\)/gu, "$1")
      .replace(/<\/?\w+[^>]*>|[*_`\\]/gu, "") ?? null,
  );
}

const EXTRACT =
  /^### \d+\. (https?:\/\/\S+)\n([\s\S]*?)(?=^### \d+\. http|$(?![\s\S]))/gmu;
const HEADING = /^# (.+)$/mu;

function titlesIn(output: string): Map<string, string | null> {
  return new Map(
    [...output.matchAll(EXTRACT)].map(([, address = "", text = ""]) => [
      address.replace(/\/$/u, ""),
      plainTitle(HEADING.exec(text)?.[1]),
    ]),
  );
}

function look(
  did: PageLook["did"],
  addresses: readonly string[],
  asked: string | null = null,
  output = "",
): PageLook | null {
  const titles = titlesIn(output);
  const pages = new Map(
    addresses.flatMap((address) => {
      const url = publicPage(address);
      const title = titles.get(address.replace(/\/$/u, "")) ?? null;
      return url === null ? [] : [[url, { url, title }] as const];
    }),
  );
  return pages.size === 0
    ? null
    : {
        kind: "page",
        did,
        pages: [...pages.values()].slice(0, MOST_PAGES),
        asked: tidy(asked),
      };
}

export function fetched(url: string, prompt: string | null): PageLook | null {
  return look("read", [url], prompt);
}

export function pagesOfTool(
  name: string,
  addresses: readonly string[],
  output: string,
): PageLook | null {
  if (/navigate|open_(?:page|url|tab)/iu.test(name)) {
    return look("opened", addresses);
  }
  return /extract|fetch|crawl|scrape/iu.test(name)
    ? look("read", addresses, null, output)
    : null;
}

export function openedPages(shell: Shell): PageLook | null {
  const addresses = shell.pipelines.flat().flatMap(([name, ...words]) => {
    const [verb = ""] = subcommand(words);
    const isBrowser =
      name === "open" ||
      (name === "playwright-cli" && /^(?:open|goto|tab-new)$/u.test(verb));
    return isBrowser ? words.filter((word) => /^https?:/u.test(word)) : [];
  });
  return look("opened", addresses);
}

const NOT_ONLY_READING =
  /^(?:-[a-zA-Z]*[bcdDEFHIKoOQTuwXx][a-zA-Z]*|--(?:data.*|request|form.*|user|header|head|output.*|remote-.*|json|upload-file|cookie.*|write-out|config|proxy.*|oauth.*|cert.*|key.*))(?:=.*)?$/u;
const NO_PAGE =
  /^https?:\/\/(?:api|cdn|registry|static|codeload|storage)\d*\.|\/api\/|\.(?!html?$|php$|md$|txt$)[a-z][a-z0-9]{1,6}$/iu;

export function readWithCurl(shell: Shell): PageLook | null {
  const calls = shell.pipelines.flat().filter(([name]) => name === "curl");
  const [words] = calls;
  if (words === undefined || calls.length > 1) return null;
  const isOnly = shell.pipelines.every(
    (pipeline) =>
      pipeline.includes(words) ||
      pipeline.every((known) => doing(known) === undefined),
  );
  if (!isOnly || words.some((word) => NOT_ONLY_READING.test(word))) return null;
  const addresses = words.filter((word) => /^https?:/u.test(word));
  const [address = ""] = addresses;
  if (addresses.length !== 1) return null;
  return RAW.test(address) ||
    !NO_PAGE.test(
      address.replace(/[?#].*$/u, "").replace(/^(https?:\/\/[^/]+)$/u, "$1/"),
    )
    ? look("read", addresses)
    : null;
}
