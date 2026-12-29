import { deepEqual } from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { test } from "node:test";

const SOURCES = join(import.meta.dirname, "../Sources");
const ONLY_PLACE = "Views/Presenting.swift";
const PLAIN = /\.(?:sheet|popover|fullScreenCover)\(\s*(?:item|isPresented):/gu;

test("opens sheets, popovers and covers only through Presenting.swift", () => {
  const plain = globSync("**/*.swift", { cwd: SOURCES })
    .filter((file) => file !== ONLY_PLACE)
    .flatMap((file) => {
      const text = readFileSync(join(SOURCES, file), "utf8");
      return Array.from(
        text.matchAll(PLAIN),
        ({ index }) => `${file}:${text.slice(0, index).split("\n").length}`,
      );
    });
  deepEqual(
    plain,
    [],
    "Use presentsSheet, presentsPopover or presentsCover: a Mac takes its first look without the app's objects, and may crash.",
  );
});
