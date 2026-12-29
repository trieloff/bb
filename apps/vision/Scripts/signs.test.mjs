import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import os from "node:os";
import path from "node:path";
import { after, test } from "node:test";
import { expressionOf, makeSigns, namesIn, profileFor } from "./signs.mjs";

const place = realpathSync(mkdtempSync(path.join(os.tmpdir(), "signs-test-")));
after(() => rmSync(place, { recursive: true, force: true }));

test("reads the names in the app's code, or fails", () => {
  const app = path.dirname(import.meta.dirname);
  const swift = readFileSync(
    path.join(app, "Sources/Attention/GiantSign.swift"),
    "utf8",
  );
  assert.equal(namesIn(swift).length, swift.match(/^ +case /gmu).length);
  assert.throws(() => namesIn("enum GiantSign {}"));
  assert.throws(() => namesIn('    case bad = "giant.a) + b("'));
  assert.equal(expressionOf("shippingbox.3"), ".shippingbox._3");
  assert.equal(expressionOf("9.1.arrow"), "._9._1.arrow");
});

test("doesn't run SF Giant's tools beside the keys", async () => {
  const code = path.join(place, "Sources/Attention");
  mkdirSync(code, { recursive: true });
  writeFileSync(
    path.join(code, "GiantSign.swift"),
    '    case bee = "giant.bee"\n',
  );
  await assert.rejects(
    makeSigns(place, { CI: "true", ASC_KEY_ID: "key" }),
    /before the keys/u,
  );
});

const onMac = { skip: process.platform !== "darwin" };
test("keeps the tools from files, the net and other folders", onMac, () => {
  const [work, tools] = ["work", "tools"].map((name) => path.join(place, name));
  mkdirSync(work);
  mkdirSync(tools);
  const secret = path.join(place, "secret");
  writeFileSync(secret, "key");
  const run = (...command) =>
    spawnSync("/usr/bin/sandbox-exec", [
      ...["-p", profileFor(work, tools)],
      ...command,
    ]).status;
  assert.equal(run("/usr/bin/touch", path.join(work, "sign")), 0);
  assert.notEqual(run("/usr/bin/touch", path.join(place, "sign")), 0);
  assert.notEqual(run("/bin/cat", secret), 0);
  assert.notEqual(run("/usr/bin/nc", "-z", "-G", "2", "127.0.0.1", "22"), 0);
  assert.notEqual(run("/usr/bin/security", "list-keychains"), 0);
});
