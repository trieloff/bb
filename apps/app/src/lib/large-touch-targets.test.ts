// @vitest-environment jsdom

import { readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { getDefaultStore } from "jotai";
import { afterEach, describe, expect, it } from "vitest";
import {
  initializeTouchTargets,
  LARGE_TOUCH_TARGETS_STORAGE_KEY,
  largeTouchTargetsAtom,
  TOUCH_TARGETS_ATTRIBUTE,
} from "./large-touch-targets";

const here = dirname(fileURLToPath(import.meta.url));
const root = document.documentElement;

afterEach(() => {
  getDefaultStore().set(largeTouchTargetsAtom, false);
  root.removeAttribute(TOUCH_TARGETS_ATTRIBUTE);
});

describe("larger touch targets", () => {
  it("follows the preference in both directions", () => {
    const stop = initializeTouchTargets();
    expect(root.hasAttribute(TOUCH_TARGETS_ATTRIBUTE)).toBe(false);

    getDefaultStore().set(largeTouchTargetsAtom, true);
    expect(root.getAttribute(TOUCH_TARGETS_ATTRIBUTE)).toBe("large");
    expect(localStorage.getItem(LARGE_TOUCH_TARGETS_STORAGE_KEY)).toBe("true");

    getDefaultStore().set(largeTouchTargetsAtom, false);
    expect(root.hasAttribute(TOUCH_TARGETS_ATTRIBUTE)).toBe(false);
    stop();
  });

  it("sets the same attribute from the same key before the first paint", () => {
    const html = readFileSync(join(here, "..", "..", "index.html"), "utf8");
    const inlineScript =
      [...html.matchAll(/<script>([\s\S]*?)<\/script>/gu)]
        .map((match) => match[1])
        .find((source) => source.includes(TOUCH_TARGETS_ATTRIBUTE)) ?? "";
    expect(inlineScript).toContain(`"${LARGE_TOUCH_TARGETS_STORAGE_KEY}"`);
    expect(inlineScript).toContain(`"${TOUCH_TARGETS_ATTRIBUTE}"`);
  });
});
