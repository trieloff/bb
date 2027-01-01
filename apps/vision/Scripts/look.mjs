#!/usr/bin/env node
import { spawn } from "node:child_process";
import { once } from "node:events";
import path from "node:path";
import { productsIn } from "./builds.mjs";

const PATIENCE = 90_000;
const NO_ONE = "http://127.0.0.1:9";
const PROFILE = {
  id: "test",
  label: "Test",
  serverURL: NO_ONE,
  mode: "direct",
};

export const argumentsFor = (profile) => [
  ...["-ApplePersistenceIgnoreState", "YES", "-looksAtItself", "YES"],
  ...[
    "-servers",
    `<${Buffer.from(JSON.stringify([profile])).toString("hex")}>`,
  ],
  ...["-activeServer", profile.id],
];

export async function opens(program) {
  const app = spawn(program, argumentsFor(PROFILE), {
    stdio: ["ignore", "ignore", "pipe"],
    timeout: PATIENCE,
    killSignal: "SIGKILL",
  });
  let words = "";
  app.stderr.on("data", (data) => (words += data));
  const [code, signal] = await once(app, "close");
  const said = words
    .split("\n")
    .filter((line) => line.startsWith("The window"));
  const isGood = code === 0 && said.length > 0;
  const end = `It ended with ${signal ?? code}:\n${words.slice(-2000)}`;
  console.log(`${isGood ? "✔" : "✘"} The Mac app: ${said.at(-1) ?? end}`);
  return isGood;
}

export const looks = ({ folder }) =>
  opens(
    path.join(
      productsIn(folder, "macosx"),
      "Debug-maccatalyst/DoubbleVision.app/Contents/MacOS/DoubbleVision",
    ),
  );

if (import.meta.main) process.exit((await opens(process.argv[2])) ? 0 : 1);
