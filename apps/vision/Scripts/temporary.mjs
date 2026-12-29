import { mkdtempSync, readdirSync, rmSync, statSync } from "node:fs";
import os from "node:os";
import path from "node:path";

const DAY = 24 * 60 * 60 * 1000;
const OURS =
  /^bb-vision-(builds|check|check-test|parts|queue|runs|temporary|tree)-\w{6}$/u;
const SIGNALS = { SIGHUP: 1, SIGINT: 2, SIGTERM: 15 };

const mine = new Set();
let isReady = false;

export function removeFolder(folder) {
  rmSync(folder, { recursive: true, force: true, maxRetries: 3 });
  mine.delete(folder);
}

export function exitOnSignals() {
  if (isReady) return;
  isReady = true;
  for (const [signal, number] of Object.entries(SIGNALS))
    process.on(signal, () => process.exit(128 + number));
  process.on("exit", () => mine.forEach(removeFolder));
}

export function clearOldFolders(parent = os.tmpdir(), now = Date.now()) {
  for (const entry of readdirSync(parent, { withFileTypes: true })) {
    if (!entry.isDirectory() || !OURS.test(entry.name)) continue;
    const folder = path.join(parent, entry.name);
    try {
      if (now - statSync(folder).mtimeMs > DAY) removeFolder(folder);
    } catch (error) {
      if (!["ENOENT", "ENOTEMPTY", "EACCES", "EPERM"].includes(error.code))
        throw error;
    }
  }
}

export function makeFolder(kind) {
  exitOnSignals();
  clearOldFolders();
  const folder = mkdtempSync(path.join(os.tmpdir(), `bb-vision-${kind}-`));
  mine.add(folder);
  return folder;
}
