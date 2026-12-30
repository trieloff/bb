import { deepEqual } from "node:assert/strict";
import { createHash } from "node:crypto";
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

const RELEASE =
  "quickjs-amalgam.zip of https://github.com/quickjs-ng/quickjs/releases/tag/v0.18.0, SHA-256 6c05066a6b62b483e2ba0f83d7a16688c6958182b214bfd693529434cef84a9e";
const ENGINE = {
  "quickjs-amalgam.c":
    "c58c7ee45ac100e89add606aa5a35ddd7648d8252835c5389b9439c9c9fcfc24",
  "quickjs.h":
    "6d3879c856551653a1c64fabe52d6d07dc84e97bac3df45848df626702fc30de",
};

test("has QuickJS-NG as it was released", () => {
  for (const [name, sum] of Object.entries(ENGINE)) {
    const file = readFileSync(join(import.meta.dirname, "../Engine", name));
    deepEqual(
      createHash("sha256").update(file).digest("hex"),
      sum,
      `${name} isn't the one in ${RELEASE}`,
    );
  }
});
