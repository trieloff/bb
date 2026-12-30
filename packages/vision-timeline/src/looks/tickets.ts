import type { DisplayLook } from "../display.js";
import { tidy } from "./bb.js";

type Tickets = Extract<DisplayLook, { kind: "tickets" }>;

const MOST = 6;
const TICKET =
  /"thread":"(?<id>(?:slack|teams|discord|portal):[^"]+)","title":"(?<title>(?:[^"\\]|\\.)*)"(?<rest>[^{}]{0,1200})/gu;

function text(value: string | undefined): string | null {
  if (value === undefined) return null;
  try {
    return tidy(JSON.parse(`"${value}"`) as string);
  } catch {
    return tidy(value);
  }
}

const MESSAGE =
  /^\{"thread":"(?<id>(?:slack|teams|discord|portal):[^"]+)","message":"[^"]*","from":"(?<from>(?:[^"\\]|\\.)*)"[^{}]{0,80}?"text":"(?<text>(?:[^"\\]|\\.)*)/u;

function message(output: string): Tickets | null {
  const { id = "", from, text: said } = MESSAGE.exec(output)?.groups ?? {};
  const title = text(said?.replace(/\\$/u, ""));
  return title === null
    ? null
    : {
        kind: "tickets",
        items: [
          {
            title,
            customer: text(from),
            channel: null,
            platform: id.split(":")[0] ?? "",
            isResolved: null,
            isUrgent: false,
            url: null,
          },
        ],
        count: 1,
      };
}

export function tickets(output: string): Tickets | null {
  const items = [...output.matchAll(TICKET)].flatMap(({ groups = {} }) => {
    const field = (name: string) =>
      text(
        new RegExp(`"${name}":"((?:[^"\\\\]|\\\\.)*)"`, "u").exec(
          groups.rest ?? "",
        )?.[1],
      );
    const title = text(groups.title);
    if (title === null) return [];
    const isResolved =
      field("resolution") === "resolved" ||
      (groups.rest ?? "").includes('"resolved":true');
    return [
      {
        title,
        customer: field("customer"),
        channel: field("channel"),
        platform: groups.id?.split(":")[0] ?? "",
        isResolved,
        isUrgent: /^(?:critical|high)$/u.test(field("urgency") ?? ""),
        url: field("link"),
      },
    ];
  });
  const matched = Number(/^\{"matched":(\d+)/u.exec(output)?.[1] ?? 0);
  return items.length === 0
    ? message(output)
    : {
        kind: "tickets",
        items: items.slice(0, MOST),
        count: Math.max(matched, items.length),
      };
}
