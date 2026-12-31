import type { TimelineRow } from "@bb/server-contract";
import { describe, expect, it } from "vitest";
import type { DisplayLook } from "../src/display.js";
import { cadence } from "../src/looks/bb.js";
import { callBody } from "../src/activity.js";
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
    expect(ran(command, `Thread ${ONE} updated\n`)).toEqual({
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
    expect(ran("cat test.log", output)).toMatchObject({ kind: "file" });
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
    const seen = { kind: "github", did: "seen", items: [{ number: 12 }] };
    expect(ran("gh pr checks 12 | head -3", output)).toMatchObject(seen);
    expect(ran("gh pr checks 12 | grep fail", output)).toMatchObject(seen);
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
      isAgain: false,
      woke: null,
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

  it("says where a small thing can be done", () => {
    const some = tool(
      "mcp__bb__post_decision_card",
      {
        summary: "Two things are left",
        looseEnds: ["Update the app", "Buy brushes"],
        looseEndDevices: [
          { item: "Update the app", devices: ["mac"] },
          { item: "Something else", devices: ["car"] },
          "odd",
        ],
      },
      "Posted. …",
      10,
    );
    const look = lookOf(some, [some]);
    expect(
      look?.kind === "decision" && look.items.map(({ devices }) => devices),
    ).toEqual([["mac"], []]);
  });

  it("has only the words of a link, as the card does", () => {
    const linked = tool(
      "mcp__bb__post_decision_card",
      {
        summary: "Paint is at [the shop](https://example.test/shop_(old)).",
        questions: [
          { question: "Is [this blue](https://example.test/b) fine?" },
        ],
        nextSteps: ["Order at https://example.test/order"],
        looseEnds: ["Try [the app](http://example.test) [today](later)"],
        looseEndDevices: [
          { item: "Try the app [today](later)", devices: ["mac"] },
        ],
      },
      "Posted. …",
      10,
    );
    const answer = said(12, "Answer to “Is this blue fine?”: Yes");
    expect(lookOf(linked, [linked, answer])).toMatchObject({
      summary: "Paint is at the shop.",
      items: [
        { text: "Is this blue fine?", state: "answered", answer: "Yes" },
        { text: "Order at https://example.test/order" },
        { text: "Try the app [today](later)", devices: ["mac"] },
      ],
    });
  });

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
    "open -a Simulator",
  ])("leaves %s to the terminal", (command) => {
    expect(ran(command, "text")).toBeNull();
  });
});

describe("what git says", () => {
  it.each([
    [
      "git log --oneline -3 | cat",
      "1a2b3c4 (HEAD -> paint, origin/paint) Paint the kiosk\n2b3c4d5 Water the plants\n",
      null,
    ],
    [
      "cd /demo && git log -2 --format='%h %ar %s'",
      "1a2b3c4 2 hours ago Paint the kiosk\n2b3c4d5 1 day ago Water the plants\n",
      START - 7_200_000,
    ],
    [
      "git log -2 --format='%h %cI %s'",
      "1a2b3c4 2027-01-15T07:00:00Z Paint the kiosk\n2b3c4d5 2027-01-14T07:00:00Z Water the plants\n",
      Date.parse("2027-01-15T07:00:00Z"),
    ],
  ])("shows the commits of %s", (command, output, at) => {
    expect(ran(command, output)).toMatchObject({
      kind: "commits",
      count: 2,
      items: [
        { subject: "Paint the kiosk", at },
        { subject: "Water the plants" },
      ],
    });
  });

  it("shows how a working copy stands", () => {
    expect(
      ran(
        "cd /demo/kiosk && git status -sb",
        "## paint...origin/paint [ahead 2, behind 1]\n M a.ts\nM  b.ts\n?? c.ts\n D d.ts\nUU e.ts\n",
      ),
    ).toEqual({
      kind: "copy",
      branch: "paint",
      ahead: 2,
      behind: 1,
      changed: 2,
      added: 1,
      deleted: 1,
      conflicts: 1,
      folder: "kiosk",
    });
    const clean = { kind: "copy", changed: 0, added: 0 };
    expect(ran("git status --short", "")).toMatchObject(clean);
    expect(ran("git status --short; sed -n 1,9p a.ts", "")).toBeNull();
  });

  it("reads git's long words, too", () => {
    expect(
      ran(
        "git status",
        `On branch paint
Your branch and 'origin/paint' have diverged,
and have 2 and 1 different commits each, respectively.

You have unmerged paths.

Changes to be committed:
	modified:   a.ts
	renamed:    b.ts -> c.ts

Unmerged paths:
	both modified:   d.ts

Changes not staged for commit:
	modified:   a.ts
	deleted:    e.ts

Untracked files:
  (use "git add <file>..." to include in what will be committed)
	f.ts
	docs/
`,
      ),
    ).toMatchObject({
      branch: "paint",
      ahead: 2,
      behind: 1,
      changed: 2,
      added: 2,
      deleted: 1,
      conflicts: 1,
    });
  });

  it("calls a copy clean only if git says so", () => {
    const clean = { changed: 0, added: 0, deleted: 0, conflicts: 0 };
    const long = (rest: string) => `On branch paint\n\n${rest}\n`;
    const untracked = long(
      'Untracked files:\n  (use "git add <file>...")\n\ta.ts\n\nnothing added to commit but untracked files present',
    );
    expect(ran("git status", untracked)).toMatchObject({ ...clean, added: 1 });
    expect(
      ran("git status", long("nothing to commit, working tree clean")),
    ).toMatchObject(clean);
    expect(ran("git status -sb", "## paint\n")).toMatchObject(clean);
    for (const [command, output] of [
      ["git status | head -1", "On branch paint\n"],
      ["git status -uno", long("nothing to commit (use -u to show …)")],
      ["git status -- docs", long("nothing to commit, working tree clean")],
      ["git status -sb | head -1", "## paint\n"],
      ["git status --short -uno", ""],
      ["git status --short src", ""],
      ["git status --short | grep blue", ""],
    ] as const) {
      expect(ran(command, output)).toBeNull();
    }
  });

  it.each([
    [
      "git diff --stat",
      " src/a.ts | 8 +++++++-\n logo.png | Bin 0 -> 12 bytes\n 2 files changed, 7 insertions(+), 1 deletion(-)\n",
    ],
    ["git diff --numstat", "7\t1\tsrc/a.ts\n-\t-\tlogo.png\n0\t0\tlogo.png\n"],
    [
      "gh pr diff 12",
      `diff --git a/src/a.ts b/src/a.ts\n--- a/src/a.ts\n+++ b/src/a.ts\n@@ -1 +1,7 @@\n-old\n${"+new\n".repeat(7)}diff --git a/logo.png b/logo.png\nBinary files differ\n`,
    ],
  ])("counts the lines of %s", (command, output) => {
    expect(ran(command, output)).toEqual({
      kind: "changes",
      files: [
        { path: "src/a.ts", added: 7, removed: 1, isRough: false },
        { path: "logo.png", added: 0, removed: 0, isRough: false },
      ],
      count: 2,
      added: 7,
      removed: 1,
    });
  });

  it("says where git's bars are too short to count both sides", () => {
    const stat = [
      ` src/a.ts | 101 ${"+".repeat(31)}-`,
      ` src/b.ts | 200 ${"+".repeat(40)}`,
      " 2 files changed, 300 insertions(+), 1 deletion(-)\n",
    ].join("\n");
    expect(ran("git diff --stat", stat)).toMatchObject({
      files: [
        { path: "src/a.ts", isRough: true },
        { path: "src/b.ts", added: 200, removed: 0, isRough: false },
      ],
      added: 300,
      removed: 1,
    });
  });
});

describe("builds and linters", () => {
  it.each([
    [
      "pnpm exec turbo run typecheck",
      "src/a.ts(47,70): error TS2345: Too blue.\n",
      "types",
    ],
    [
      "xcodebuild build -scheme Kiosk 2>&1 | grep error:",
      "/demo/src/a.ts:47:12: error: Too blue.\n/demo/src/a.ts:47:12: error: Too blue.\n",
      "build",
    ],
    [
      "cargo clippy",
      "error[E0425]: Too blue.\n  --> src/a.ts:47:5\n   |\n",
      "lint",
    ],
    [
      "npx biome check src",
      "src/a.ts:47:5 lint/style/blue ━━━━━━\n\n  × Too blue.\n",
      "lint",
    ],
  ])("shows what %s found", (command, output, of) => {
    const look = {
      kind: "build",
      of,
      isFailed: true,
      errors: 1,
      warnings: 0,
      problems: [{ place: "a.ts:47", text: "Too blue." }],
    };
    expect(ran(command, output)).toEqual(look);
    expect(ran(command, output, failed)).toEqual(look);
  });

  it("says that all is well only where it's proven", () => {
    const fine = { kind: "build", isFailed: false, errors: 0 };
    expect(ran("npx tsc --noEmit", "")).toMatchObject(fine);
    expect(
      ran("npx oxlint src", "Found 0 warnings and 0 errors.\n"),
    ).toMatchObject(fine);
    expect(
      ran("npx oxlint src", "Found 2 warnings and 3 errors.\n"),
    ).toMatchObject({ isFailed: true, errors: 3, warnings: 2 });
    expect(ran("xcodebuild build | tail -1", "note: done")).toBeNull();
    expect(ran("npx tsc --noEmit | head; ls", "")).toBeNull();
    expect(ran("npx tsc --noEmit | grep docs/", "")).toBeNull();
    expect(
      ran("npx biome check; node a.mjs", "Checked 3 files in 2ms.\n"),
    ).toBeNull();
  });
});

describe("runs on GitHub", () => {
  it.each([
    [
      "gh run view 7 -R demo/kiosk",
      "JOBS\n✓ lint in 14s (ID 71)\nX e2e in 2m3s (ID 72)\n* unit (ID 73)\n- preview in 0s (ID 74)\n",
    ],
    [
      "gh run view 7 --json conclusion,jobs",
      '{"conclusion":"","status":"in_progress","jobs":[{"name":"lint","conclusion":"success","status":"completed","steps":[{"name":"a","conclusion":"success"}]},{"name":"e2e","conclusion":"failure"},{"name":"unit","conclusion":"","status":"in_progress"},{"name":"preview","conclusion":"skipped"}]}',
    ],
    [
      "gh pr checks 12 | awk -F'\\t' '{print $1, $2}'",
      "lint pass\ne2e fail\nunit pending\npreview skipping\n",
    ],
  ])("counts the jobs of %s", (command, output) => {
    expect(ran(command, output)).toEqual({
      kind: "results",
      of: "checks",
      passed: 1,
      failed: 1,
      running: 1,
      skipped: 1,
      failures: ["e2e"],
    });
  });

  it("counts runs, but no logs", () => {
    expect(
      ran(
        "gh run list --limit 2",
        "completed\tsuccess\tPaint\tCI\tmain\tpush\t1\nin_progress\t\tWater\tCI\tmain\tpush\t2\n",
      ),
    ).toMatchObject({ kind: "results", of: "runs", passed: 1, running: 1 });
    expect(ran("gh run view 7 --log-failed", "e2e\tfailure\tx")).toBeNull();
  });

  it.each([
    [
      "gh pr list -R demo/kiosk",
      "12\tPaint the kiosk\tpaint\tOPEN\t2027-01-15T07:00:00Z\n13\tWater the plants\twater\tDRAFT\t2027-01-14T07:00:00Z\n",
    ],
    [
      "gh pr list -R demo/kiosk --json number,title",
      '[{"number":12,"title":"Paint the kiosk"},{"number":13,"title":"Water the plants"}]',
    ],
    [
      "gh search prs paint --json number,title,url",
      '[{"number":12,"title":"Paint the kiosk","url":"https://github.com/demo/kiosk/pull/12"},{"number":13,"title":"Water the plants","url":"https://github.com/demo/kiosk/pull/13"}]',
    ],
  ])("lists what %s found", (command, output) => {
    expect(ran(command, output)).toEqual({
      kind: "github",
      did: "listed",
      folder: null,
      items: [
        {
          sort: "pull",
          number: 12,
          repo: "demo/kiosk",
          title: "Paint the kiosk",
        },
        {
          sort: "pull",
          number: 13,
          repo: "demo/kiosk",
          title: "Water the plants",
        },
      ],
    });
  });

  it.each([
    [
      "gh search prs --author=@me --json number,title,repository",
      '[{"number":12,"title":"Paint it","repository":{"name":"kiosk","nameWithOwner":"demo/kiosk"}},{"number":12,"title":"Paint it","repository":{"name":"shop","nameWithOwner":"demo/shop"}}]',
    ],
    [
      "gh search prs --author=@me",
      "demo/kiosk\t12\topen\tPaint it\t\t2027-01-15T07:00:00Z\ndemo/shop\t12\topen\tPaint it\t\t2027-01-15T07:00:00Z\n",
    ],
  ])("keeps apart what %s found in two repositories", (command, output) => {
    expect(ran(command, output)).toMatchObject({
      did: "listed",
      items: [
        { number: 12, repo: "demo/kiosk", title: "Paint it" },
        { number: 12, repo: "demo/shop", title: "Paint it" },
      ],
    });
  });

  it.each([
    [
      "gh search prs --author=@me --json number,title",
      '[{"number":12,"title":"Paint it"}]',
    ],
    [
      "gh pr list -R demo/kiosk; gh pr list -R demo/shop",
      "12\tPaint it\tpaint\tOPEN\n13\tSell it\tsell\tOPEN\n",
    ],
    [
      "gh pr list; gh issue list",
      "12\tPaint it\tpaint\tOPEN\n13\tOPEN\tSell it\t\t2027-01-15\n",
    ],
  ])("doesn't guess whose number it is in %s", (command, output) => {
    expect(ran(command, output)).toBeNull();
  });

  it("knows the numbers a loop goes through", () => {
    expect(
      ran("for n in 12 13; do gh pr view $n -R demo/kiosk --json state; done"),
    ).toMatchObject({
      did: "seen",
      items: [{ number: 12 }, { number: 13 }],
    });
    expect(ran("for n in $(cat list); do gh pr view $n; done")).toBeNull();
    expect(
      ran(
        "for n in 12 13; do gh pr view $n; done; for n in 14 15; do gh pr merge $n; done",
      ),
    ).toBeNull();
  });
});

describe("files", () => {
  it("shows the first lines of what was read, and from where", () => {
    expect(
      ran(
        "cd /demo && sed -n 40,41p src/a.ts; sed -n 1,9p src/b.ts",
        "a\nb\nc\n",
      ),
    ).toEqual({
      kind: "file",
      path: "src/a.ts",
      skill: null,
      about: null,
      from: 40,
      others: ["src/b.ts"],
      lines: ["a", "b"],
    });
    const row = tool("Read", { file_path: "/demo/a.ts" }, " 7→a\n 8→b\n");
    expect(lookOf(row, [row])).toMatchObject({
      from: 7,
      lines: ["a", "b"],
    });
  });

  it("introduces a skill", () => {
    const row = tool(
      "read",
      { path: "/demo/skills/paint/SKILL.md", offset: null },
      '---\nname: paint\ndescription: "Paints kiosks."\n---\n\n# Paint\n',
    );
    expect(lookOf(row, [row])).toMatchObject({
      skill: "paint",
      about: "Paints kiosks.",
    });
  });

  it.each([
    "cat .env",
    "cat src/a.ts; cat .env",
    "cat ~/.ssh/id_ed25519",
    "cat logo.png",
    "sed -n 1,9p a.ts; grep -n blue b.ts",
    "echo hello; cat a.ts",
    "cat a.ts | grep blue",
    "sed -i '' s/a/b/ a.ts",
  ])("leaves %s to the terminal", (command) => {
    expect(ran(command, "text")).toBeNull();
  });
});

describe("tools behind the gateway", () => {
  it("shows whose question an agent read", () => {
    const row = tool(
      "bb:bb_mcp_call_tool",
      { name: "helpdesk__get_thread", arguments: { thread: "slack:1" } },
      '{"thread":"slack:1:2","title":"Which \\"blue\\"?","customer":"demo","channel":"kiosk","platform":"slack","link":"https://example.com/1","resolution":"open","urgency":"high","messages":[{"text":"cut',
    );
    expect(lookOf(row, [row])).toEqual({
      kind: "tickets",
      count: 1,
      items: [
        {
          title: 'Which "blue"?',
          customer: "demo",
          channel: "kiosk",
          platform: "slack",
          isResolved: false,
          isUrgent: true,
          url: "https://example.com/1",
        },
      ],
    });
  });

  it.each([
    ["vault:get_secret", { repo: "demo/kiosk", name: "PAINT_KEY" }],
    [
      "bb:bb_mcp_call_tool",
      {
        name: "vault__get_secret",
        arguments: { repo: "demo/kiosk", name: "PAINT_KEY" },
      },
    ],
  ])("never shows a secret %s gave", (name, args) => {
    const row = tool(name, args, "very-blue");
    const look = lookOf(row, [row]);
    expect(look).toEqual({
      kind: "secret",
      did: "read",
      name: "PAINT_KEY",
      vault: "demo/kiosk",
    });
    const body = JSON.stringify(callBody(row, "whole"));
    expect(body).toContain("PAINT_KEY");
    expect(body).not.toContain("very-blue");
  });

  it("never shows a secret that was saved", () => {
    const row = tool(
      "set_secret",
      { repo: "demo/kiosk", name: "PAINT_KEY", value: "very-blue" },
      "Saved.",
    );
    expect(JSON.stringify(callBody(row, "whole"))).not.toContain("very-blue");
  });
});

describe("answers and downloads", () => {
  it.each([
    [
      "curl -s http://localhost:8080/health?token=abc",
      '{"state":"ready","token":"abc","parts":[1]}',
      [
        "localhost:8080",
        "/health",
        null,
        "GET",
        [{ name: "state", value: "ready" }],
      ],
    ],
    [
      "curl -s -o /dev/null -w '%{http_code}\\n' -d a=b https://example.com/things",
      "201\n",
      ["example.com", "/things", 201, "POST", []],
    ],
    [
      "curl -s -w '%{http_code}' https://example.com/health",
      '{"parts":120,"state":"ready"}200',
      [
        "example.com",
        "/health",
        200,
        "GET",
        [
          { name: "parts", value: "120" },
          { name: "state", value: "ready" },
        ],
      ],
    ],
    [
      "curl -sIL https://example.com/",
      "HTTP/2 301 \r\nlocation: /a\r\n\r\nHTTP/2 200 \r\n",
      ["example.com", "/", 200, "GET", []],
    ],
    [
      "npm view typescript version",
      "7.1.2\n",
      [
        "npmjs.com",
        "typescript",
        null,
        "GET",
        [{ name: "version", value: "7.1.2" }],
      ],
    ],
  ] as const)(
    "shows what %s was told",
    (command, output, [host, path, status, method, fields]) => {
      expect(ran(command, output)).toEqual({
        kind: "answer",
        host,
        path,
        status,
        method,
        fields,
      });
    },
  );

  it("shows a file that came, but none that didn't", () => {
    const command =
      "curl -fsSL -o paint.zip https://example.com/v1/paint-1.2.zip && ls -l";
    const look = {
      kind: "download",
      name: "paint-1.2.zip",
      host: "example.com",
    };
    expect(ran(command, "paint.zip")).toEqual(look);
    expect(ran(command, "curl: (28) Failed to connect")).toBeNull();
    expect(ran("curl -s -o /dev/null https://example.com/a.zip")).toBeNull();
  });
});

describe("several in one call", () => {
  it("has a row for each, in their order", () => {
    expect(
      ran(
        `bb thread show ${ONE} --json 2>/dev/null; python3 tidy.py; gh pr list -R demo/kiosk --json number,title --jq '.[]|"\\(.number) \\(.title)"'`,
        "tidy\n12 Paint the kiosk\n13 Water the plants\n",
      ),
    ).toMatchObject({
      kind: "several",
      parts: [
        { look: { kind: "threads", threads: [{ id: ONE }] } },
        { sign: "python", name: "python3", look: null },
        { look: { did: "listed", items: [{ number: 12 }, { number: 13 }] } },
      ],
    });
  });

  it("is one again if there's nothing else to see", () => {
    expect(ran("cd /demo; echo ==; gh pr view 12; date", "==")).toMatchObject({
      kind: "github",
      did: "seen",
    });
    expect(
      ran("node a.mjs; python3 b.py; go build; make; gh pr view 12", ""),
    ).toBeNull();
  });
});

describe("waking up", () => {
  const args = { pullRequestUrl: PULL };
  const done = "Snoozed until Sat 9:30 (2027-01-16T08:30:00.000Z).";
  const snoozed = (seq: number) => tool("snooze_this_thread", args, done, seq);

  it.each([
    ["Your snooze has ended.", "time", null],
    [
      `GitHub pull request #12 changed while this thread was snoozed.\nPaint\n${PULL}\n\nWhat changed:\n- New review\n- New commit`,
      "pull",
      "New review",
    ],
    ["Go on, please", "message", null],
  ])("tells what ended the snooze: %s", (text, by, what) => {
    const [first, again] = [snoozed(1), snoozed(5)];
    const rows = [first, again, said(9, text)];
    expect(lookOf(again, rows)).toMatchObject({
      isAgain: true,
      woke: { at: START, by, what },
    });
    expect(lookOf(first, [first])).toMatchObject({
      isAgain: false,
      woke: null,
    });
  });
});
