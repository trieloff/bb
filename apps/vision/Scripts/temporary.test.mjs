import assert from "node:assert/strict";
import { mkdirSync, readdirSync, utimesSync, writeFileSync } from "node:fs";
import path from "node:path";
import { test } from "node:test";
import { clearOldFolders, makeFolder } from "./temporary.mjs";

test("removes what scripts left more than a day ago, and nothing else", () => {
  const place = makeFolder("temporary");
  const now = Date.now();
  const make = (name, hours) => {
    const folder = path.join(place, name);
    mkdirSync(folder);
    writeFileSync(path.join(folder, "Shop.sil"), "");
    const time = new Date(now - hours * 60 * 60 * 1000);
    utimesSync(folder, time, time);
  };
  make("bb-vision-check-a1B2c3", 25);
  make("bb-vision-builds-a1B2c3", 25);
  const others = [
    ["bb-vision-check-d4E5f6", 23],
    ["bb-vision-notes-a1B2c3", 25],
    ["bb-vision-check-pictures", 25],
    ["shop-check-a1B2c3", 25],
  ];
  for (const other of others) make(...other);
  clearOldFolders(place, now);
  assert.deepEqual(
    readdirSync(place).sort(),
    others.map(([name]) => name).sort(),
  );
});
