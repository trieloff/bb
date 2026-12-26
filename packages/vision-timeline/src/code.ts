import type { Emitter } from "highlight.js";
import hljs from "highlight.js/lib/common";
import applescript from "highlight.js/lib/languages/applescript";
import awk from "highlight.js/lib/languages/awk";
import clojure from "highlight.js/lib/languages/clojure";
import cmake from "highlight.js/lib/languages/cmake";
import dart from "highlight.js/lib/languages/dart";
import dockerfile from "highlight.js/lib/languages/dockerfile";
import elixir from "highlight.js/lib/languages/elixir";
import elm from "highlight.js/lib/languages/elm";
import erb from "highlight.js/lib/languages/erb";
import glsl from "highlight.js/lib/languages/glsl";
import groovy from "highlight.js/lib/languages/groovy";
import handlebars from "highlight.js/lib/languages/handlebars";
import haskell from "highlight.js/lib/languages/haskell";
import http from "highlight.js/lib/languages/http";
import julia from "highlight.js/lib/languages/julia";
import lisp from "highlight.js/lib/languages/lisp";
import nginx from "highlight.js/lib/languages/nginx";
import nix from "highlight.js/lib/languages/nix";
import ocaml from "highlight.js/lib/languages/ocaml";
import powershell from "highlight.js/lib/languages/powershell";
import protobuf from "highlight.js/lib/languages/protobuf";
import scala from "highlight.js/lib/languages/scala";
import vim from "highlight.js/lib/languages/vim";

export const CODE_KINDS = [
  "plain",
  "keyword",
  "string",
  "comment",
  "value",
  "name",
  "type",
  "attribute",
  "tag",
  "added",
  "removed",
] as const;

type CodeKind = (typeof CODE_KINDS)[number];

const KIND_OF_SCOPE: Readonly<Record<string, CodeKind>> = {
  addition: "added",
  attr: "attribute",
  attribute: "attribute",
  built_in: "type",
  bullet: "value",
  "char.escape": "value",
  class: "plain",
  code: "string",
  comment: "comment",
  deletion: "removed",
  doctag: "keyword",
  function: "plain",
  keyword: "keyword",
  link: "string",
  literal: "value",
  meta: "name",
  "meta.keyword": "keyword",
  "meta.string": "string",
  name: "tag",
  number: "value",
  params: "plain",
  property: "attribute",
  quote: "comment",
  regexp: "string",
  section: "name",
  selector: "tag",
  "selector-attr": "tag",
  "selector-class": "tag",
  "selector-id": "tag",
  "selector-pseudo": "tag",
  "selector-tag": "tag",
  string: "string",
  subst: "plain",
  symbol: "value",
  tag: "plain",
  "template-tag": "keyword",
  "template-variable": "attribute",
  title: "name",
  "title.class": "type",
  type: "type",
  variable: "attribute",
  "variable.constant": "value",
  "variable.language": "keyword",
};

const LANGUAGE_OF_NAME: Readonly<Record<string, string>> = {
  astro: "xml",
  bash_profile: "bash",
  bashrc: "bash",
  cfg: "ini",
  cmakelists: "cmake",
  conf: "ini",
  containerfile: "dockerfile",
  editorconfig: "ini",
  elv: "bash",
  entitlements: "xml",
  env: "bash",
  envrc: "bash",
  fastfile: "ruby",
  gitconfig: "ini",
  gradle: "groovy",
  ipynb: "json",
  json5: "json",
  jsonc: "json",
  jsonl: "json",
  mdx: "markdown",
  ndjson: "json",
  npmrc: "ini",
  podfile: "ruby",
  profile: "bash",
  proto: "protobuf",
  svelte: "xml",
  vue: "xml",
  webmanifest: "json",
  xcconfig: "ini",
  xcprivacy: "xml",
  zprofile: "bash",
  zshenv: "bash",
  zshrc: "bash",
};

function kindOf(scope: string): CodeKind | undefined {
  for (let name = scope; ; name = name.slice(0, name.lastIndexOf("."))) {
    const kind = KIND_OF_SCOPE[name];
    if (kind !== undefined || !name.includes(".")) return kind;
  }
}

class RunEmitter implements Emitter {
  readonly runs: number[] = [];
  readonly #open: number[] = [0];

  addText(text: string): void {
    this.#add(text.length, this.#open.at(-1) ?? 0);
  }

  startScope(name: string): void {
    const kind = kindOf(name);
    this.#open.push(
      kind === undefined ? (this.#open.at(-1) ?? 0) : CODE_KINDS.indexOf(kind),
    );
  }

  endScope(): void {
    this.#open.pop();
  }

  openNode(name: string): void {
    this.startScope(name);
  }

  closeNode(): void {
    this.endScope();
  }

  __addSublanguage(emitter: Emitter): void {
    if (!(emitter instanceof RunEmitter)) return;
    for (let at = 0; at + 1 < emitter.runs.length; at += 2) {
      this.#add(emitter.runs[at] ?? 0, emitter.runs[at + 1] ?? 0);
    }
  }

  finalize(): void {}

  toHTML(): string {
    return "";
  }

  #add(length: number, kind: number): void {
    if (length === 0) return;
    const last = this.runs.length - 1;
    if (this.runs[last] === kind) {
      this.runs[last - 1] = (this.runs[last - 1] ?? 0) + length;
    } else {
      this.runs.push(length, kind);
    }
  }
}

for (const [name, language] of Object.entries({
  applescript,
  awk,
  clojure,
  cmake,
  dart,
  dockerfile,
  elixir,
  elm,
  erb,
  glsl,
  groovy,
  handlebars,
  haskell,
  http,
  julia,
  lisp,
  nginx,
  nix,
  ocaml,
  powershell,
  protobuf,
  scala,
  vim,
})) {
  hljs.registerLanguage(name, language);
}
hljs.configure({ __emitter: RunEmitter });

export function languageOf(name: string): string | null {
  const file = (name.split("/").at(-1) ?? "").toLowerCase();
  const parts = file.split(".").filter((part) => part.length > 0);
  for (const part of [parts.at(-1), parts[0]]) {
    if (part === undefined) continue;
    const language = LANGUAGE_OF_NAME[part] ?? part;
    const known = hljs.getLanguage(language);
    if (known === hljs.getLanguage("plaintext")) continue;
    if (known !== undefined) return language;
  }
  return null;
}

export function codeRuns(code: string, name: string): string {
  const language = languageOf(name);
  if (language === null) return "[]";
  const { _emitter } = hljs.highlight(code, { language, ignoreIllegals: true });
  return JSON.stringify(_emitter instanceof RunEmitter ? _emitter.runs : []);
}

export { filePage, pageTokens } from "./pages.js";
