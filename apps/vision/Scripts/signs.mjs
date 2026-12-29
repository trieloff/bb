#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";

const TOOLS = {
  url: "https://sf-giant-releases.edwardsanchez.workers.dev/sf-giant/1.0.0/c7df3f44b5c8/SFGiantBaker.zip",
  sha256: "0b20739d3bea4fb1fe2b338c1fffcad0ee5787184b857d66a6b016c27d3aabe5",
};
const CACHE = path.join(os.homedir(), "Library/Caches/bb-vision-signs");

const sha256 = (data) => createHash("sha256").update(data).digest("hex");
const json = (value) => `${JSON.stringify(value, null, 2)}\n`;

export function namesIn(swift) {
  const names = [...swift.matchAll(/^ +case \w+ = "([^"]*)"$/gmu)].map(
    ([, name]) => name,
  );
  const strange = names.find((name) => !/^giant(?:\.[a-z0-9]+)+$/u.test(name));
  if (names.length === 0 || strange !== undefined)
    throw new Error(`Can't read the signs in GiantSign.swift: ${strange}`);
  return names.map((name) => name.slice("giant.".length)).sort();
}

export const expressionOf = (name) =>
  `.${name.replace(/(^|\.)(?=\d)/gu, "$1_")}`;

export function profileFor(work, tools) {
  return `(version 1)
(allow default)
(deny network*)
(deny file-write*)
(allow file-write* (subpath "${work}") (literal "/dev/null"))
(deny file-read*
  (subpath "/Users") (subpath "/Volumes") (subpath "/Library/Keychains")
  (subpath "/private/var/folders") (subpath "/private/tmp"))
(allow file-read* (subpath "${work}") (subpath "${tools}"))
(deny mach-lookup
  (global-name "com.apple.SecurityServer") (global-name "com.apple.securityd.xpc")
  (global-name "com.apple.pasteboard.1"))
`;
}

async function toolsZip() {
  const kept = path.join(CACHE, `${TOOLS.sha256}.zip`);
  if (existsSync(kept) && sha256(readFileSync(kept)) === TOOLS.sha256)
    return kept;
  const response = await fetch(TOOLS.url).catch((error) => {
    throw new Error(`Can't get SF Giant's tools: ${error.cause ?? error}`);
  });
  if (!response.ok)
    throw new Error(`Can't get SF Giant's tools: ${response.status}`);
  const data = Buffer.from(await response.arrayBuffer());
  if (sha256(data) !== TOOLS.sha256)
    throw new Error("SF Giant's tools aren't the ones Scripts/signs.mjs knows");
  mkdirSync(CACHE, { recursive: true });
  const draft = `${kept}.${process.pid}`;
  writeFileSync(draft, data);
  renameSync(draft, kept);
  return kept;
}

function draw(names, zip, place) {
  const [work, tools] = ["work", "tools"].map((name) => path.join(place, name));
  mkdirSync(work);
  execFileSync("/usr/bin/unzip", ["-q", zip, "-d", tools]);
  const bundle = path.join(tools, "SFGiantBaker.artifactbundle");
  const [wanted, list, out] = ["Names.swift", "list.json", "Out.xcassets"].map(
    (name) => path.join(work, name),
  );
  writeFileSync(
    wanted,
    `import SFGiant\nlet signs: Void = SFGiant.include(${names.map(expressionOf).join(", ")})\n`,
  );
  writeFileSync(list, JSON.stringify([wanted]));
  execFileSync(
    "/usr/bin/sandbox-exec",
    [
      ...["-p", profileFor(work, tools), path.join(bundle, "SFGiantBakerTool")],
      ...[out, path.join(bundle, "SFGiantSymbolReader"), "--source-list", list],
    ],
    {
      cwd: work,
      env: { PATH: "/usr/bin:/bin", HOME: work, TMPDIR: work },
      stdio: ["ignore", "pipe", "inherit"],
      timeout: 120_000,
    },
  );
  return (name) =>
    readFileSync(
      path.join(out, `sfgiant.custom.${name}.symbolset/${name}.svg`),
    );
}

function write(catalog, names, drawingOf) {
  const info = { author: "xcode", version: 1 };
  mkdirSync(catalog);
  writeFileSync(path.join(catalog, "Contents.json"), json({ info }));
  for (const name of names) {
    const folder = path.join(catalog, `giant.${name}.symbolset`);
    const filename = `${name}.svg`;
    mkdirSync(folder);
    writeFileSync(path.join(folder, filename), drawingOf(name));
    const symbols = [{ filename, idiom: "universal" }];
    writeFileSync(path.join(folder, "Contents.json"), json({ info, symbols }));
  }
}

export async function makeSigns(app, env = process.env) {
  const swift = path.join(app, "Sources/Attention/GiantSign.swift");
  const names = namesIn(readFileSync(swift, "utf8"));
  const folder = path.join(app, "SFGiant");
  const note = path.join(folder, "made-from.txt");
  const from = sha256(
    [TOOLS.sha256, readFileSync(import.meta.filename), ...names].join("\n"),
  );
  if (existsSync(note) && readFileSync(note, "utf8") === from) return false;
  if (env.CI && env.ASC_KEY_ID)
    throw new Error(
      "Run Scripts/signs.mjs before the keys are here: it runs SF Giant's tools",
    );
  const zip = await toolsZip();
  const place = realpathSync(
    mkdtempSync(path.join(os.tmpdir(), "bb-vision-signs-")),
  );
  try {
    const drawingOf = draw(names, zip, place);
    const made = path.join(place, "made");
    mkdirSync(made);
    write(path.join(made, "Signs.xcassets"), names, drawingOf);
    writeFileSync(path.join(made, "made-from.txt"), from);
    rmSync(folder, { recursive: true, force: true });
    execFileSync("/bin/cp", ["-R", made, folder]);
  } finally {
    rmSync(place, { recursive: true, force: true });
  }
  return true;
}

if (import.meta.main && process.argv[2] === "--checksum") {
  console.log(TOOLS.sha256);
} else if (import.meta.main) {
  const isNew = await makeSigns(path.dirname(import.meta.dirname));
  if (isNew) console.log("Took the signs from SF Giant.");
}
