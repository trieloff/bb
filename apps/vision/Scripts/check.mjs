#!/usr/bin/env node
import { execFileSync, spawn } from "node:child_process";
import { globSync, mkdtempSync, rmSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { lackOfModules, modulesFor, versionsFor } from "./builds.mjs";

const APP = path.dirname(import.meta.dirname);
const XCRUN = "/usr/bin/xcrun";
const SERVER_FILES = [
  "ServerProfile",
  "ServerAddress",
  "CredentialStore",
  "ConnectClient",
  "ConnectPairing",
].map((name) => `Sources/Model/${name}.swift`);
const SHARED = [
  "Sources/Attention/**/*.swift",
  "Sources/Shared/**/*.swift",
  ...SERVER_FILES,
];
const APP_FILES = ["Sources/**/*.swift", "Widgets/OneCard*.swift"];
const onMac = (sdk) => {
  const support = `${sdk}/System/iOSSupport`;
  const frameworks = `${support}/System/Library/Frameworks`;
  return [
    ...["-F", frameworks, "-Fsystem", frameworks],
    ...["-I", `${support}/usr/lib/swift`],
  ];
};
const CHECKS = {
  ios: {
    sdk: "iphonesimulator",
    target: "arm64-apple-ios26.0-simulator",
    module: "BBVision",
    files: [...APP_FILES, "Widgets/FlockActivityViews.swift"],
    except: "Sources/Vision/",
    needsModules: true,
    build: "phone",
  },
  mac: {
    sdk: "macosx",
    target: "arm64-apple-ios26.0-macabi",
    module: "BBVision",
    files: APP_FILES,
    except: "Sources/Vision/",
    needsModules: true,
    build: "mac",
    options: onMac,
  },
  vision: {
    sdk: "xrsimulator",
    target: "arm64-apple-xros26.0-simulator",
    module: "BBVision",
    files: APP_FILES,
    except: "Sources/Handheld/",
    needsModules: true,
    build: "vision",
  },
  watch: {
    sdk: "watchsimulator",
    target: "arm64-apple-watchos26.0-simulator",
    module: "BBVisionWatch",
    files: [
      "Watch/{App,Model,Views,Talk,Common}/**/*.swift",
      "Sources/Shell/VoiceRecorder.swift",
      ...SHARED,
    ],
  },
  widgets: {
    sdk: "iphonesimulator",
    target: "arm64-apple-ios26.0-simulator",
    module: "BBVisionWidgets",
    files: ["Widgets/**/*.swift", ...SHARED],
    options: () => ["-application-extension", "-parse-as-library"],
  },
};

const names = process.argv.slice(2);
const unknown = names.filter((name) => !(name in CHECKS));
if (unknown.length > 0) {
  console.log(`usage: node Scripts/check.mjs [${Object.keys(CHECKS).join("|")} …]

Checks the types without a build, of all platforms or of those named. It takes the
packages' modules from the last build for that platform, and fails without them.`);
  process.exit(names.includes("--help") ? 0 : 1);
}

function filesOf({ files, except }) {
  const found = files.map((pattern) => [
    pattern,
    globSync(pattern, { cwd: APP }),
  ]);
  const empty = found.find(([, matches]) => matches.length === 0);
  if (empty) throw new Error(`There's nothing at ${empty[0]}`);
  return [...new Set(found.flatMap(([, matches]) => matches))]
    .filter((file) => !except || !file.startsWith(except))
    .sort();
}

function compile(args) {
  return new Promise((resolve, reject) => {
    const child = spawn("/usr/bin/nice", ["-n", "10", XCRUN, ...args], {
      cwd: APP,
      stdio: ["ignore", "pipe", "pipe"],
    });
    const output = [];
    for (const stream of [child.stdout, child.stderr])
      stream.on("data", (chunk) => output.push(chunk));
    child.on("error", reject);
    child.on("close", (code) =>
      resolve({ code, output: Buffer.concat(output).toString("utf8") }),
    );
  });
}

async function check(name) {
  const { sdk, target, module, needsModules, build, options } = CHECKS[name];
  const files = filesOf(CHECKS[name]);
  const lack = needsModules && lackOfModules(name, versionsFor(APP));
  if (lack)
    throw new Error(
      `${lack}. A build brings them: node Scripts/test.mjs --build-only ${build}`,
    );
  const sdkPath = execFileSync(XCRUN, ["--sdk", sdk, "--show-sdk-path"], {
    encoding: "utf8",
  }).trim();
  const folder = mkdtempSync(path.join(os.tmpdir(), "bb-vision-check-"));
  try {
    const { code, output } = await compile([
      ...["swiftc", "-emit-sil", "-Onone", "-wmo", "-j", "4"],
      ...["-o", path.join(folder, "check.sil")],
      ...["-sdk", sdkPath, "-target", target],
      ...["-swift-version", "6", "-module-name", module, "-D", "DEBUG"],
      ...(needsModules ? ["-I", modulesFor(name)] : []),
      ...(options?.(sdkPath) ?? []),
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
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
}

for (const name of names.length > 0 ? names : Object.keys(CHECKS)) {
  const began = Date.now();
  const time = () => `${Math.round((Date.now() - began) / 1000)} s`;
  try {
    const warnings = await check(name);
    console.log([`✔ ${name}, ${time()}`, ...warnings].join("\n"));
  } catch (error) {
    console.log(`✘ ${name}, ${time()}\n${error.message}`);
    process.exitCode = 1;
  }
}
