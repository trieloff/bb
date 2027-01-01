import assert from "node:assert/strict";
import { chmodSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { test } from "node:test";
import { argumentsFor, opens } from "./look.mjs";

async function outcomeOf(t, script) {
  const folder = mkdtempSync(path.join(tmpdir(), "look-"));
  t.after(() => rmSync(folder, { recursive: true }));
  const app = path.join(folder, "app");
  writeFileSync(app, `#!/bin/sh\n${script}\n`);
  chmodSync(app, 0o755);
  const log = t.mock.method(console, "log", () => {});
  const isGood = await opens(app);
  return { isGood, words: log.mock.calls.at(-1).arguments[0] };
}

test("goes by what the app says of its window", async (t) => {
  const shown = await outcomeOf(t, 'echo "The window shows something." >&2');
  assert.deepEqual(shown, {
    isGood: true,
    words: "✔ The Mac app: The window shows something.",
  });
  const empty = 'echo "The window stayed empty." >&2; exit 1';
  const { isGood, words } = await outcomeOf(t, empty);
  assert.ok(!isGood);
  assert.match(words, /^✘ .* stayed empty/u);
});

test("isn't content with an app that ends without a word", async (t) => {
  const { isGood, words } = await outcomeOf(t, 'echo "no library" >&2');
  assert.ok(!isGood);
  assert.match(words, /It ended with 0:\nno library/u);
});

test("hands the app a server as its defaults keep it", () => {
  const given = argumentsFor({ id: "shop" });
  const kept = given[given.indexOf("-servers") + 1].slice(1, -1);
  const servers = Buffer.from(kept, "hex").toString();
  assert.deepEqual(JSON.parse(servers), [{ id: "shop" }]);
  assert.equal(given[given.indexOf("-activeServer") + 1], "shop");
});
