import { getDefaultStore } from "jotai";
import { createBooleanPreferenceAtom } from "@/lib/browser-storage";

export const LARGE_TOUCH_TARGETS_STORAGE_KEY = "bb.largeTouchTargets";
export const TOUCH_TARGETS_ATTRIBUTE = "data-touch-targets";

export const largeTouchTargetsAtom = createBooleanPreferenceAtom(
  LARGE_TOUCH_TARGETS_STORAGE_KEY,
  false,
);

function applyTouchTargets(): void {
  const root = document.documentElement;
  if (getDefaultStore().get(largeTouchTargetsAtom)) {
    root.setAttribute(TOUCH_TARGETS_ATTRIBUTE, "large");
  } else {
    root.removeAttribute(TOUCH_TARGETS_ATTRIBUTE);
  }
}

/** Returns a function that stops following the preference. */
export function initializeTouchTargets(): () => void {
  applyTouchTargets();
  return getDefaultStore().sub(largeTouchTargetsAtom, applyTouchTargets);
}
