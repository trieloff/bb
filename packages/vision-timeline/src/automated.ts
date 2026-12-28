import type { DisplayNotice } from "./display.js";

type Reading = Pick<DisplayNotice, "beside" | "sort" | "text"> & {
  name: string;
};

const SNOOZE = /^Your snooze has ended\b/u;
const PULL =
  /^GitHub pull request (#\d+) changed while this thread was snoozed\.\n(?:(?!https:\/\/)(.+)\n)?(https:\/\/\S+)\n\nWhat changed:\n([\s\S]+?)(?:\n\nPlease inspect .*)?$/u;
const CALLBACK = /^(Callback)(?: \([^)\n]{1,40}\))?:\s+/u;
const REMINDER = /^([^\n().:]{3,40}) \(automated [^)\n]*\)[.:]?\s+/u;
const SCRIPT =
  /^(?![^:\n]*\b(?:an?|my|our|that|the|this|your)\b)((?:[\w-]+ ){1,3}(?:janitor|sweeper|watchdog|watcher)):\s+(?=\S)/iu;
const TAG = /^\[([a-z][a-z -]{1,23})\]\s+/u;

const literal = (text: string) => text.replace(/[\\[\]*_`<>]/gu, "\\$&");

const capitalized = (text: string) =>
  text.slice(0, 1).toUpperCase() + text.slice(1);

export function readAutomated(text: string): Reading | null {
  if (SNOOZE.test(text)) {
    return { sort: "snooze", name: "Snooze ended", text, beside: null };
  }
  const pull = PULL.exec(text);
  if (pull !== null) {
    const [, number = "", title, url = "", changes = ""] = pull;
    const link = `[${literal(title ?? url)}](${url})`;
    return {
      sort: "pull",
      name: `${number} changed`,
      text: `${link}\n\n${changes}`,
      beside: changes,
    };
  }
  const reminder =
    CALLBACK.exec(text) ??
    REMINDER.exec(text) ??
    SCRIPT.exec(text) ??
    TAG.exec(text);
  if (reminder === null) return null;
  const [lead, name = ""] = reminder;
  return {
    sort: "automation",
    name: capitalized(name),
    text: capitalized(text.slice(lead.length)),
    beside: null,
  };
}
