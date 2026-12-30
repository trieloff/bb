#!/usr/bin/env node
import { execFileSync, spawn } from "node:child_process";
import path from "node:path";
import { lackOfModules, modulesFor, versionsFor } from "./builds.mjs";
import { filesOf, readProject, targetsFor } from "./project.mjs";
import { takeCheckTurn } from "./queue.mjs";
import { exitOnSignals, makeFolder, removeFolder } from "./temporary.mjs";

const APP = path.dirname(import.meta.dirname);
const XCRUN = "/usr/bin/xcrun";
const PLATFORMS = {
  ios: {
    destination: "iOS",
    sdk: "iphonesimulator",
    triple: (system) => `arm64-apple-ios${system}-simulator`,
    build: "phone",
  },
  mac: {
    destination: "macCatalyst",
    sdk: "macosx",
    triple: (system) => `arm64-apple-ios${system}-macabi`,
    build: "mac",
  },
  vision: {
    destination: "visionOS",
    sdk: "xrsimulator",
    triple: (system) => `arm64-apple-xros${system}-simulator`,
    build: "vision",
  },
  watch: {
    destination: "watchOS",
    sdk: "watchsimulator",
    triple: (system) => `arm64-apple-watchos${system}-simulator`,
    build: "watch",
  },
};
const DESTINATIONS = Object.values(PLATFORMS).map(
  ({ destination }) => destination,
);
const NAMES = [...Object.keys(PLATFORMS), "widgets"];

const names = process.argv.slice(2);
if (names.some((name) => !NAMES.includes(name))) {
  console.log(`usage: node Scripts/check.mjs [${NAMES.join("|")} …]

Checks the types without a build: of every target in project.yml with its tests, for all
platforms or those named, or of the widgets alone. It takes the packages' modules from
the last build for that platform, and fails without them.`);
  process.exit(names.includes("--help") ? 0 : 1);
}

const running = new Set();
process.on("exit", () => {
  for (const { pid } of running) {
    try {
      process.kill(-pid, "SIGTERM");
    } catch (error) {
      if (!["ESRCH", "EPERM"].includes(error.code)) throw error;
    }
  }
});

function compile(args) {
  return new Promise((resolve, reject) => {
    const child = spawn("/usr/bin/nice", ["-n", "10", XCRUN, ...args], {
      cwd: APP,
      stdio: ["ignore", "pipe", "pipe"],
      detached: true,
    });
    if (child.pid) running.add(child);
    const output = [];
    for (const stream of [child.stdout, child.stderr])
      stream.on("data", (chunk) => output.push(chunk));
    child.on("error", reject);
    child.on("close", (code) => {
      running.delete(child);
      resolve({ code, output: Buffer.concat(output).toString("utf8") });
    });
  });
}

const ask = (...args) => execFileSync(XCRUN, args, { encoding: "utf8" }).trim();

function optionsFor(name, sdk) {
  const root = ask("--sdk", sdk, "--show-sdk-path");
  const platform = ask("--sdk", sdk, "--show-sdk-platform-path");
  const compiler = path.dirname(path.dirname(ask("-f", "swiftc")));
  const support = `${root}/System/iOSSupport`;
  const frameworks = `${support}/System/Library/Frameworks`;
  return {
    all: [
      ...["-sdk", root],
      ...(name === "mac"
        ? [
            ...["-F", frameworks, "-Fsystem", frameworks],
            ...["-I", `${support}/usr/lib/swift`],
          ]
        : []),
    ],
    tests: [
      ...["-F", `${platform}/Developer/Library/Frameworks`],
      ...["-I", `${platform}/Developer/usr/lib`],
      ...["-plugin-path", `${compiler}/lib/swift/host/plugins/testing`],
    ],
  };
}

async function check(name, target, options, folder) {
  const { destination, triple, build } = PLATFORMS[name];
  const files = filesOf(APP, target.name, target.target, destination);
  const versions = target.needsPackages ? versionsFor(APP) : null;
  const lack = versions && lackOfModules(name, versions);
  if (lack)
    throw new Error(
      `${lack}. A build brings them: node Scripts/test.mjs --build-only ${build}`,
    );
  const modules = versions && modulesFor(name, versions);
  const { code, output } = await compile([
    ...["swiftc", "-emit-sil", "-Onone", "-wmo", "-j", "4"],
    ...["-o", path.join(folder, `${target.name}.sil`)],
    ...["-target", triple(target.system), "-swift-version", target.swift],
    ...["-module-name", target.module, "-D", "DEBUG"],
    ...(target.isTested
      ? [
          "-enable-testing",
          "-emit-module-path",
          path.join(folder, `${target.module}.swiftmodule`),
        ]
      : []),
    ...(target.isExtension ? ["-application-extension"] : []),
    ...(files.some((file) => path.basename(file) === "main.swift")
      ? []
      : ["-parse-as-library"]),
    ...(modules ? ["-I", modules, "-F", modules] : []),
    ...target.modules.flatMap((module) => ["-I", module]),
    ...(target.needs.length > 0 ? ["-I", folder] : []),
    ...options.all,
    ...(target.isTest ? options.tests : []),
    ...files,
  ]);
  const found = output
    .split("\n")
    .filter((line) => /(^|: )(error|warning): /u.test(line));
  const problems = [...new Set(found)].sort();
  if (code === 0) return problems;
  const isExplained = problems.some((line) => line.includes("error: "));
  throw new Error(
    (isExplained ? problems : output.split("\n").slice(-20)).join("\n"),
  );
}

async function checkAll(name, targets) {
  const options = optionsFor(name, PLATFORMS[name].sdk);
  const folder = makeFolder("check");
  const failed = new Set();
  try {
    for (const target of targets) {
      const began = Date.now();
      const title = () =>
        `${name} ${target.name}, ${Math.round((Date.now() - began) / 1000)} s`;
      try {
        const broken = target.needs.find((other) => failed.has(other));
        if (broken) throw new Error(`Not checked, as ${broken} has errors`);
        const warnings = await check(name, target, options, folder);
        console.log([`✔ ${title()}`, ...warnings].join("\n"));
      } catch (error) {
        failed.add(target.name);
        console.log(`✘ ${title()}\n${error.message}`);
        process.exitCode = 1;
      }
    }
  } finally {
    removeFolder(folder);
  }
}

exitOnSignals();
const project = readProject(APP);
const isWhole = (name) => names.length === 0 || names.includes(name);
const leave = process.env.CI ? async () => {} : await takeCheckTurn();
try {
  for (const [name, { destination }] of Object.entries(PLATFORMS)) {
    const targets = targetsFor(project, destination, DESTINATIONS).filter(
      ({ isExtension }) =>
        isWhole(name) || (isExtension && names.includes("widgets")),
    );
    if (targets.length > 0) await checkAll(name, targets);
    else if (isWhole(name)) throw new Error(`No target is for ${name}`);
  }
} finally {
  await leave();
}
