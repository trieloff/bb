import type { TimelineRow } from "@bb/server-contract";
import { describe, expect, it } from "vitest";
import type { DisplayLook } from "../src/display.js";
import { cadence } from "../src/looks/bb.js";
import { lookOf } from "../src/looks/index.js";

const START = 1_800_000_000_000;
const ONE = "thr_aaaaaaaaaa";
const TWO = "thr_bbbbbbbbbb";
const PULL = "https://github.com/demo/kiosk/pull/12";

type CommandRow = Extract<TimelineRow, { workKind: "command" }>;
type ToolRow = Extract<TimelineRow, { workKind: "tool" }>;
type FetchRow = Extract<TimelineRow, { workKind: "web-fetch" }>;

function base(seq: number) {
  return {
    id: `row-${seq}`,
    threadId: "thr_demo",
    turnId: "t1",
    sourceSeqStart: seq,
    sourceSeqEnd: seq,
    startedAt: START,
    createdAt: START,
  };
}

function ran(
  command: string,
  output = "",
  rest: Partial<CommandRow> = {},
): DisplayLook | null {
  const row = {
    ...base(1),
    kind: "work",
    workKind: "command",
    status: "completed",
    callId: "call-1",
    command,
    description: null,
    cwd: "/demo",
    source: null,
    output,
    exitCode: 0,
    completedAt: START + 500,
    approvalStatus: null,
    activityIntents: [],
    ...rest,
  } as CommandRow;
  return lookOf(row, [row]);
}

function tool(
  toolName: string,
  toolArgs: ToolRow["toolArgs"],
  output: string,
  seq = 1,
): ToolRow {
  return {
    ...base(seq),
    kind: "work",
    workKind: "tool",
    status: "completed",
    callId: `call-${seq}`,
    toolName,
    toolArgs,
    title: toolName,
    label: null,
    output,
    completedAt: START + 500,
    approvalStatus: null,
    activityIntents: [],
  } as unknown as ToolRow;
}

function said(seq: number, text: string): TimelineRow {
  return {
    ...base(seq),
    kind: "conversation",
    role: "user",
    messageSeq: seq,
    text,
  } as unknown as TimelineRow;
}

const failed: Partial<CommandRow> = { status: "error", exitCode: 1 };
const cut: Partial<CommandRow> = {
  outputPreview: { shownChars: 0, totalChars: 9000 },
} as unknown as Partial<CommandRow>;

describe("threads", () => {
  it.each([
    [`bb thread spawn --title "Paint the kiosk" --prompt "Blue, please."`],
    [
      `"$BB_CLI" thread create --title='Paint the kiosk' --prompt "$(cat <<'EOF'\nBlue, please.\nEOF\n)"`,
    ],
    [
      `f=$(mktemp)\ncat > "$f" <<'EOF'\nBlue,\nplease.\nEOF\nbb thread spawn --title "Paint the kiosk" --prompt-file "$f" --json`,
    ],
  ])("shows the thread that was started by %s", (command) => {
    expect(ran(command, `Thread spawned: ${ONE}\n`)).toEqual({
      kind: "threads",
      did: "started",
      threads: [{ id: ONE, title: "Paint the kiosk" }],
      text: "Blue, please.",
    });
  });

  it("takes the new thread's id, not its parent's", () => {
    expect(
      ran(
        `bb thread spawn --parent-thread ${TWO} --prompt "$TEXT" --json`,
        `{\n  "id": "${ONE}",\n  "parentThreadId": "${TWO}"\n}`,
      ),
    ).toEqual({
      kind: "threads",
      did: "started",
      threads: [{ id: ONE, title: null }],
      text: null,
    });
  });

  it.each([
    [`cd /demo && bb thread tell ${ONE} 'Blue is fine.'`],
    [
      `M=$(mktemp); cat > $M <<'EOF'\nBlue is fine.\nEOF\nbb thread tell ${ONE} --message-file $M`,
    ],
    [
      `git status; bb thread tell ${ONE} --message-file - <<'EOF'\nBlue is fine.\nEOF`,
    ],
  ])("shows what was said by %s", (command) => {
    expect(ran(command, `Thread ${ONE} steered\n`)).toEqual({
      kind: "threads",
      did: "told",
      threads: [{ id: ONE, title: null }],
      text: "Blue is fine.",
    });
  });

  it("shows several threads without a text", () => {
    expect(
      ran(
        `for t in ${ONE} ${TWO}; do bb thread archive $t; done`,
        `Thread ${ONE} archived\nThread ${TWO} archived\n`,
      ),
    ).toEqual({
      kind: "threads",
      did: "archived",
      threads: [
        { id: ONE, title: null },
        { id: TWO, title: null },
      ],
      text: null,
    });
  });

  it("shows whom a command waits for while it runs", () => {
    expect(
      ran(`bb thread wait ${ONE}`, "", { status: "pending", exitCode: null }),
    ).toMatchObject({ did: "waited", threads: [{ id: ONE }] });
  });

  it("shows a thread that was read, but not beside other work", () => {
    expect(ran(`bb thread log ${ONE} | tail -40`, "…")).toMatchObject({
      did: "read",
    });
    expect(ran(`bb thread log ${ONE}; node build.mjs`, "…")).toBeNull();
  });

  it("guesses nothing", () => {
    expect(ran("bb thread tell $T 'Hello'", "")).toBeNull();
    expect(ran("bb thread spawn --help", `Usage … ${ONE}`)).toBeNull();
    expect(
      ran(`bb thread tell ${ONE} hi`, "No such thread", failed),
    ).toBeNull();
    expect(ran(`echo "bb thread tell ${ONE}"`, "")).toBeNull();
  });
});

describe("pull requests and issues", () => {
  it.each([
    [`gh pr create --title "Paint the kiosk" --body-file b.md`],
    [`cd /demo && git push -q && gh pr create -t 'Paint the kiosk' -b ""`],
  ])("shows what was opened by %s", (command) => {
    expect(ran(command, `${PULL}\n`)).toEqual({
      kind: "github",
      did: "opened",
      items: [
        {
          sort: "pull",
          number: 12,
          repo: "demo/kiosk",
          title: "Paint the kiosk",
        },
      ],
      folder: null,
    });
  });

  it.each([
    [
      "gh pr merge 12 --squash",
      "✓ Squashed and merged pull request #12",
      "merged",
    ],
    [
      "gh pr merge 12; gh pr view 12 --json state -q .state",
      "MERGED",
      "merged",
    ],
    ["gh pr merge 12 --auto --squash", "", "queued"],
    [
      "gh pr merge 12",
      "! The merge strategy is set by the merge queue",
      "queued",
    ],
    ["gh pr merge 12 --squash", "", "sent"],
    ["gh pr ready 12", '✓ "ready for review"', "ready"],
    ["gh pr close 12", "✓ Closed", "closed"],
    ["gh pr comment 12 --body hi", `${PULL}#issuecomment-1`, "commented"],
    ["gh pr view 12 --json title,number", "{}", "seen"],
  ])("tells how it went: %s", (command, output, did) => {
    expect(ran(`cd /demo/kiosk && ${command}`, output)).toMatchObject({
      kind: "github",
      did,
      items: [{ sort: "pull", number: 12 }],
      folder: "kiosk",
    });
  });

  it("takes repository and title from command and output", () => {
    expect(
      ran(
        "gh -R demo/kiosk pr view 12 --json number,title",
        '{"number":12,"title":"Paint the kiosk"}\n',
      ),
    ).toMatchObject({
      items: [{ repo: "demo/kiosk", title: "Paint the kiosk" }],
    });
  });

  it("claims nothing that was undone or refused", () => {
    expect(ran("gh pr merge 12 --disable-auto", "✓")).toBeNull();
    expect(ran("gh pr ready 12 --undo", "✓")).toBeNull();
    expect(
      ran("gh pr merge 12 || true", "X Pull request #12 is not mergeable"),
    ).toBeNull();
    expect(ran("gh pr create --title Paint", "", failed)).toBeNull();
    expect(ran("gh pr view 12; gh api repos/demo/kiosk", "")).toBeNull();
  });
});

describe("test runs and checks", () => {
  it.each([
    [
      "npx vitest run",
      " Test Files  1 passed (1)\n      Tests  2 failed | 40 passed | 1 skipped (43)\n",
      [40, 2, 1],
    ],
    ["npm test", "Tests:       1 failed, 9 passed, 10 total\n", [9, 1, 0]],
    [
      "python3 -m pytest -q",
      "==== 2 failed, 8 passed, 1 skipped in 1.24s ====\n",
      [8, 2, 1],
    ],
    [
      "lockf -k /demo/lock timeout -k 30 900 node --test",
      "ℹ tests 5\nℹ pass 4\nℹ fail 1\nℹ cancelled 0\nℹ skipped 0\n",
      [4, 1, 0],
    ],
    [
      "cargo test --workspace",
      "test result: ok. 3 passed; 0 failed; 0 ignored; 0 measured\ntest result: FAILED. 1 passed; 1 failed; 0 ignored\n",
      [4, 1, 0],
    ],
    [
      "xcodebuild test -scheme Demo",
      "\t Executed 12 tests, with 2 tests skipped and 1 failure (0 unexpected) in 3.0 (3.1) seconds\n",
      [9, 1, 2],
    ],
    [
      "swift test",
      "✔ Test run with 7 tests passed after 0.1 seconds.",
      [7, 0, 0],
    ],
    [
      "npx playwright test",
      "  1 failed\n    [chromium] › a.spec.ts:3:1 › opens\n  2 skipped\n  8 passed (4.2s)\n",
      [8, 1, 2],
    ],
  ])("counts %s", (command, output, [passed, wrong, skipped]) => {
    expect(ran(command, output)).toMatchObject({
      kind: "results",
      of: "tests",
      passed,
      failed: wrong,
      skipped,
    });
  });

  it("names what failed, and leaves out files if it knows the cases", () => {
    const output =
      "✖ opens the kiosk (2.1ms)\nℹ pass 4\nℹ fail 1\n✖ failing tests:\n✖ test/a.test.mjs (9ms)\n✖ opens the kiosk (2.1ms)\n";
    expect(ran("node --test", output, failed)).toMatchObject({
      failed: 1,
      failures: ["opens the kiosk"],
    });
  });

  it("shows no numbers of a cut output or another command", () => {
    const output = "Tests:       9 passed, 9 total\n";
    expect(ran("npm test", output, cut)).toBeNull();
    expect(ran("cat test.log", output)).toBeNull();
    expect(ran("npm test", output, failed)).toBeNull();
    expect(ran("npm test", "nothing to run")).toBeNull();
  });

  it("counts checks from the whole list only", () => {
    const line = (name: string, state: string) =>
      `${name}\t${state}\t1m2s\thttps://example.test/1\t\n`;
    const output = `${line("lint", "pass")}${line("unit", "fail")}${line("e2e", "pending")}`;
    const look = {
      kind: "results",
      of: "checks",
      passed: 1,
      failed: 1,
      running: 1,
      skipped: 0,
      failures: ["unit"],
    };
    expect(ran("gh pr checks 12", output, failed)).toEqual(look);
    expect(ran("gh pr checks 12 | head -30", output)).toEqual(look);
    expect(ran("gh pr checks 12 | head -3", output)).toBeNull();
    expect(ran("gh pr checks 12 | grep fail", output)).toBeNull();
  });
});

describe("commits", () => {
  const output =
    "[paint 1a2b3c4d5] Paint the kiosk\n 3 files changed, 40 insertions(+), 2 deletions(-)\n";

  it.each([
    [`git add a.ts && git commit -m "Paint the kiosk"`],
    [`git commit -F - <<'EOF'\nPaint the kiosk\n\nBlue.\nEOF`],
  ])("shows subject and size after %s", (command) => {
    expect(ran(command, output)).toEqual({
      kind: "commit",
      subject: "Paint the kiosk",
      files: 3,
      added: 40,
      removed: 2,
      branch: null,
    });
  });

  it("needs a sign that there was a commit", () => {
    expect(ran(`git commit -m "$SUBJECT"`, "")).toBeNull();
    expect(ran(`git commit -q -m "Paint"`, "")).toBeNull();
    expect(ran(`git commit -m "Paint"`, output, failed)).toBeNull();
  });
});

describe("automations and waiting", () => {
  it("shows name, schedule and next run", () => {
    expect(
      ran(
        `bb automation create --name "Look at the kiosk" --cron "*/10 * * * *" --timezone Europe/Berlin --json`,
        `{"id": "auto_demo1", "nextRunAt": 1800000600000}`,
      ),
    ).toEqual({
      kind: "automation",
      did: "created",
      id: "auto_demo1",
      name: "Look at the kiosk",
      schedule: "Every 10 minutes",
      next: 1_800_000_600_000,
    });
    expect(
      ran(
        "bb automation create --in 20m --script check.sh",
        "Automation created: auto_demo2\n  Name:     Look once\n",
      ),
    ).toMatchObject({ name: "Look once", next: START + 1_200_000 });
  });

  it.each([
    ["*/5 * * * *", "Every 5 minutes"],
    ["0 * * * *", "Every hour"],
    ["0 */2 * * *", "Every 2 hours"],
    ["30 8 * * 1-5", "Weekdays, 8:30"],
    ["0 9 * * 1", "Mondays, 9:00"],
    ["15 7 * * *", "Daily, 7:15"],
    ["0 0 1 * *", null],
    ["nonsense", null],
  ])("reads %s", (cron, words) => {
    expect(cadence(cron)).toBe(words);
  });

  it("shows until when the thread sleeps, from tool or command", () => {
    const output = `Snoozed until Sat 9:42 AM (2026-12-05T08:42:29.353Z). Wakes early when it is told to or when ${PULL} changes.`;
    const look = {
      kind: "snooze",
      until: Date.parse("2026-12-05T08:42:29.353Z"),
      pull: PULL,
    };
    for (const name of [
      "snooze_this_thread",
      "mcp__bb__snooze_this_thread",
      "bb:snooze_this_thread",
    ]) {
      const row = tool(name, {}, output);
      expect(lookOf(row, [row])).toEqual(look);
    }
    expect(ran("bb gtd-sidebar snooze --in 30m", output)).toEqual(look);
    const refused = tool("snooze_this_thread", {}, "Not snoozed; …");
    expect(lookOf(refused, [refused])).toBeNull();
  });
});

describe("decision cards", () => {
  const args = {
    summary: "The kiosk needs a colour.",
    questions: [
      {
        question: "Which blue?",
        options: ["Sky", "Night"],
        recommended: "Sky",
        images: ["/demo/blue.png"],
      },
    ],
    nextSteps: ["Order the paint"],
    looseEnds: ["Two brushes are missing"],
  };
  const card = tool("mcp__bb__post_decision_card", args, "Posted. …", 10);
  const items = (rows: TimelineRow[]) => {
    const look = lookOf(card, rows);
    return look?.kind === "decision"
      ? look.items.map(({ state, answer }) => [state, answer])
      : null;
  };

  it("shows question, options and steps", () => {
    expect(lookOf(card, [card])).toMatchObject({
      kind: "decision",
      summary: "The kiosk needs a colour.",
      items: [
        {
          kind: "question",
          text: "Which blue?",
          options: ["Sky", "Night"],
          recommended: "Sky",
          images: ["/demo/blue.png"],
          state: "open",
        },
        { kind: "next", text: "Order the paint" },
        { kind: "loose", text: "Two brushes are missing" },
      ],
    });
  });

  it("knows what was answered after it was posted", () => {
    expect(
      items([
        said(4, "Answer to “Which blue?”: Green"),
        card,
        said(12, "Answer to “Which blue?”: Night\n\nGo ahead: Order the paint"),
        said(14, "Please take care of this: Two brushes are missing"),
      ]),
    ).toEqual([
      ["answered", "Night"],
      ["sent", null],
      ["handedBack", null],
    ]);
  });

  it("leaves answers to a later card with that card", () => {
    const later = tool("bb:post_decision_card", args, "Posted. …", 20);
    const answer = said(22, "Answer to “Which blue?”: Night");
    expect(items([card, later, answer])?.[0]).toEqual(["open", null]);
    expect(lookOf(card, [card, later])).toMatchObject({ isReplaced: true });
    expect(lookOf(later, [card, later])).toMatchObject({ isReplaced: false });
    const refused = tool("post_decision_card", args, "Not posted; …", 20);
    expect(lookOf(refused, [refused])).toBeNull();
  });
});

describe("other tools", () => {
  it("shows a coordinator's headline and a search's pages", () => {
    const status = tool(
      "set_coordinator_status",
      { headline: "The kiosk is blue" },
      "Status updated.",
    );
    expect(lookOf(status, [status])).toEqual({
      kind: "status",
      headline: "The kiosk is blue",
    });
    const search = tool(
      "web_search_exa",
      { query: "kiosk paint" },
      "## 1. <b>Paint</b> for kiosks\n**URL:** https://example.test/paint\n",
    );
    expect(lookOf(search, [search])).toEqual({
      kind: "search",
      query: "kiosk paint",
      pages: [{ title: "Paint for kiosks", url: "https://example.test/paint" }],
    });
  });

  it("leaves everything else to the terminal", () => {
    const other = tool("some_other_tool", {}, "Posted.");
    expect(lookOf(other, [other])).toBeNull();
    expect(ran("ls -la", "total 0")).toBeNull();
  });
});

describe("web pages", () => {
  const page = (
    did: "read" | "opened",
    url: string,
    title: string | null = null,
    asked: string | null = null,
  ) => ({
    kind: "page",
    did,
    pages: [{ url, title }],
    asked,
  });

  it("shows what was fetched, with what was asked", () => {
    const row = {
      ...base(1),
      kind: "work",
      workKind: "web-fetch",
      status: "pending",
      callId: "call-1",
      url: "https://example.com/paint#blue",
      prompt: "Which blue is it?",
      pattern: null,
      completedAt: null,
    } as FetchRow;
    const look = page(
      "read",
      "https://example.com/paint",
      null,
      "Which blue is it?",
    );
    expect(lookOf(row, [row])).toEqual(look);
    expect(lookOf({ ...row, status: "error" }, [row])).toBeNull();
  });

  it("takes the titles of extracted pages", () => {
    const row = tool(
      "kagi_extract",
      { urls: ["https://example.com/a/", "https://example.org/b"] },
      "## Extracted Pages\n\n### 1. https://example.com/a/\n\n# All *services* [online](https://x.test)\n\ntext\n\n### 2. https://example.org/b\n\nno title\n",
    );
    expect(lookOf(row, [row])).toMatchObject({
      did: "read",
      pages: [
        { url: "https://example.com/a/", title: "All services online" },
        { url: "https://example.org/b", title: null },
      ],
    });
  });

  it.each([
    [
      'playwright-cli goto --tab 3 "https://example.com/inbox" 2>&1 | tail -3',
      "opened",
    ],
    ['open -g -a "Google Chrome" https://example.com/inbox', "opened"],
    [
      "cd /demo && curl -fsSL -m 20 https://example.com/inbox | sed 's/<[^>]*>//g' | head",
      "read",
    ],
  ] as const)("sees the page in %s", (command, did) => {
    expect(ran(command, "Inbox")).toEqual(
      page(did, "https://example.com/inbox"),
    );
  });

  it("leads from a raw file to its page on GitHub", () => {
    expect(
      ran(
        "curl -s https://raw.githubusercontent.com/demo/kiosk/refs/heads/main/src/a.ts",
        "x",
      ),
    ).toEqual(page("read", "https://github.com/demo/kiosk/blob/main/src/a.ts"));
  });

  it.each([
    "playwright-cli goto http://localhost:8941/inbox",
    "playwright-cli goto http://192.168.1.2/inbox",
    "playwright-cli goto https://example.com/login?token=abc",
    "playwright-cli goto https://me:pass@example.com/",
    'playwright-cli goto "https://example.com/$id"',
    "curl -s https://example.com/api/v1/things",
    "curl -s https://api.example.com/things",
    "curl -sL https://example.com/a.tar.gz | tar xz",
    "curl -s -X POST https://example.com/things",
    "curl -s -H 'Authorization: Bearer x' https://example.com/things",
    "curl -sI https://example.com/",
    "curl -s https://example.com/ ; python3 build.py",
    "open -a Simulator",
  ])("leaves %s to the terminal", (command) => {
    expect(ran(command, "text")).toBeNull();
  });
});
