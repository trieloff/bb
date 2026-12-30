const MINUTE = 60_000;
const [CHECKOUT, SEARCH] = ["thr_demo00000002", "thr_demo00000003"];
export const PUT_AWAY = "thr_archived01";
export const GONE = "thr_gone000001";
const PULL = "https://github.com/example/demo/pull/211";

const call = (workKind, rest) => ({
  kind: "work",
  workKind,
  status: "completed",
  callId: `call_look_${workKind}`,
  completedAt: Date.now() + 800,
  approvalStatus: null,
  ...rest,
});

const command = (text, output, rest = {}) =>
  call("command", {
    command: text,
    description: null,
    cwd: "/demo",
    source: null,
    output,
    exitCode: 0,
    activityIntents: [],
    ...rest,
  });

const tool = (toolName, toolArgs, output, rest = {}) =>
  call("tool", { toolName, toolArgs, output, ...rest });

const answer = (text) => ({ role: "assistant", text, turnRequest: null });

const said = (text) => ({
  role: "user",
  text,
  mentions: [],
  initiator: "user",
  senderThreadId: null,
  systemMessageKind: "unlabeled",
  systemMessageSubject: null,
  turnRequest: { isGrouped: false, kind: "message", status: "accepted" },
});

const naming = (text, ...resources) => {
  let end = 0;
  const mentions = resources.map(({ words, ...resource }) => {
    const start = text.indexOf(words, end);
    end = start + words.length;
    return { start, end, resource };
  });
  return { ...said(text), mentions };
};

const card = (args, rest) =>
  tool(
    "mcp__bb-bridge__post_decision_card",
    args,
    "Posted. The card is up.",
    rest,
  );

const posted = () => Date.now() - 25 * MINUTE;

const nextHour = () => {
  const until = new Date(Date.now() + 2.5 * 60 * MINUTE);
  until.setMinutes(30, 0, 0);
  return until.toISOString();
};

const check = (name, state) =>
  `${name}\t${state}\t1m12s\thttps://example.com/checks/${name}\t`;

const failure = ` FAIL src/header.test.ts > keeps the icon's contrast
 FAIL src/chart.test.ts > draws its labels in the text's colour

 Tests  2 failed | 71 passed | 3 skipped (76)`;

export const looks = {
  "looks-threads": () => [
    command(
      `f=$(mktemp)\ncat > "$f" <<'EOF'\nFind out why the checkout test fails now and then, and correct the test or the code.\nEOF\nbb thread spawn --title "Fix the flaky checkout test" --prompt-file "$f"`,
      `Thread spawned: ${CHECKOUT}`,
    ),
    command(
      `cd /demo && bb thread tell ${SEARCH} "The index may take a minute longer, if it finds plurals then."`,
      `Thread ${SEARCH} steered`,
    ),
    command(
      `cd /demo; bb thread tell ${PUT_AWAY} "Thanks, that's all."`,
      `Thread ${PUT_AWAY} steered`,
    ),
    command(
      `for t in ${CHECKOUT} ${SEARCH} ${PUT_AWAY} ${GONE}; do bb thread archive $t; done`,
      [CHECKOUT, SEARCH, PUT_AWAY, GONE]
        .map((id) => `Thread ${id} archived`)
        .join("\n"),
    ),
    command(
      `cd /demo; bb thread tell ${CHECKOUT} "And the receipts?"`,
      "The server can't be reached",
      { status: "error", exitCode: 1 },
    ),
  ],
  "looks-mentions": () => [
    answer(
      `The test is with @thread:${CHECKOUT} now, and @thread:${SEARCH} goes on with the plurals. @thread:${PUT_AWAY} is done.`,
    ),
  ],
  "looks-asked": () => [
    naming(
      `Ask @thread:${CHECKOUT} about @src/theme.ts, then go on.`,
      {
        words: `@thread:${CHECKOUT}`,
        kind: "thread",
        threadId: CHECKOUT,
        projectId: "proj_demo",
        label: "Fix the flaky checkout test",
      },
      {
        words: "@src/theme.ts",
        kind: "path",
        source: "workspace",
        entryKind: "file",
        path: "src/theme.ts",
        label: "theme.ts",
      },
    ),
  ],
  "looks-decisions": () => [
    card(
      {
        summary: "Two ways to draw the home page.",
        questions: [
          {
            question: "Which home page do you like better?",
            options: ["Light", "Dark"],
            recommended: "Light",
            images: [
              "/demo/pictures/home-light.png",
              "/demo/pictures/home-dark.png",
            ],
          },
        ],
      },
      { startedAt: posted() - 20 * MINUTE },
    ),
    {
      ...said("Answer to “Which home page do you like better?”: Dark"),
      startedAt: posted() - 15 * MINUTE,
    },
    card(
      {
        summary: "The toggle works in all browsers. Two choices are left.",
        questions: [
          {
            question: "Which colour should the new icon have?",
            options: ["Teal", "Blue", "Pink"],
            recommended: "Teal",
            images: ["teal.png", "blue.png", "pink.png"],
          },
          {
            question:
              "Should the toggle follow the system until someone changes it?",
            options: ["Follow the system", "Start light"],
          },
        ],
        nextSteps: ["Merge the pull request and deploy it to staging"],
      },
      { startedAt: posted(), completedAt: posted() },
    ),
  ],
  "looks-steps": () => [
    card(
      {
        summary: "Only small things are left.",
        questions: [
          {
            question: "How long should a coupon stay in the cart?",
            options: ["A day", "A week", "Until it ends"],
            recommended: "Until it ends",
          },
        ],
      },
      { startedAt: posted() - 60 * MINUTE },
    ),
    card(
      {
        summary: "Only small things are left.",
        nextSteps: ["Put the theme on staging"],
        looseEnds: ["Try it on a phone", "Tell the support team"],
      },
      { startedAt: posted() - 50 * MINUTE },
    ),
    card(
      { summary: "The theme is on staging, and nothing needs you." },
      { startedAt: posted() - 40 * MINUTE },
    ),
  ],
  "looks-ended": () => [
    ...["format", "lint", "build", "size"].map((name) =>
      command(`make ${name}`, `${name}: nothing to do`),
    ),
    card(
      {
        summary: "Everything is ready.",
        questions: [
          {
            question: "Should the theme go out today?",
            options: ["Today", "On Monday"],
          },
        ],
      },
      { startedAt: posted() - 70 * MINUTE },
    ),
  ],
  "looks-pull": () => [
    command(
      'gh pr comment 215 -R example/shop --body "The basket keeps them now."',
      "https://github.com/example/shop/pull/215#issuecomment-91",
    ),
  ],
  "looks-github": () => [
    command(
      `gh pr create --title "Add a dark theme to the settings" --body-file body.md`,
      "https://github.com/example/shop/pull/214",
    ),
    command(
      "cd /home/demo && gh pr merge 211 --squash",
      "✓ Squashed and merged pull request #211",
    ),
    command(
      "gh pr close 208 -R example/demo; gh pr close 87 -R example/demo; gh issue close 31 -R example/shop",
      "",
    ),
    command(
      "gh pr checks 214",
      [
        check("lint", "pass"),
        check("types", "pass"),
        check("unit", "pass"),
        check("e2e", "fail"),
        check("preview", "pending"),
      ].join("\n"),
      { status: "error", exitCode: 1 },
    ),
  ],
  "looks-work": () => [
    command("pnpm test", failure, {
      status: "error",
      exitCode: 1,
      callId: "call_look_tests",
      contentDeferred: true,
      completedAt: Date.now() + 74_000,
    }),
    command("node --test", "ℹ tests 128\nℹ pass 128\nℹ fail 0"),
    command(
      `git add src && git commit -m "Take the chart's colours from the theme" && git push`,
      `[dark-theme 1a2b3c4d5] Take the chart's colours from the theme\n 6 files changed, 142 insertions(+), 38 deletions(-)\nTo github.com:example/demo.git\n   0a1b2c3d4..1a2b3c4d5  dark-theme -> dark-theme`,
    ),
  ],
  "looks-web": () => [
    call("web-fetch", {
      url: "https://example.com/guides/contrast",
      prompt: "Which contrast do labels of a chart need?",
      pattern: null,
    }),
    tool(
      "web_extract",
      {
        urls: [
          "https://example.org/palette",
          "https://example.net/measurements",
        ],
      },
      "### 1. https://example.org/palette\n\n# A palette\n\nTwelve colours.\n",
    ),
    command(
      "curl -fsSL https://github.com/example/shop/pull/215 | head -40",
      "Keep coupons when a guest signs in",
    ),
    command(
      "playwright-cli goto https://example.net/measurements",
      "Opened https://example.net/measurements",
    ),
  ],
  "looks-git": () => [
    command(
      "git log -6 --format='%h %ar %s'",
      `1a2b3c4d 2 hours ago Take the chart's colours from the theme
2b3c4d5e 5 hours ago Add a switch for the dark theme
3c4d5e6f 1 day ago Keep coupons when a guest signs in
4d5e6f70 2 days ago Correct the icon's contrast
5e6f7081 3 days ago Measure all pages by night
6f708192 9 days ago Begin with the settings`,
    ),
    command(
      "cd /home/demo && git status -sb",
      `## dark-theme...origin/dark-theme [ahead 2]
 M src/theme.ts
 M src/chart.ts
?? src/night.ts`,
    ),
    command(
      "git diff --stat",
      ` src/theme.ts        | 54 +++++++++++++++++++++++++++++++++++++++++++++++------
 src/chart.ts        | 33 +++++++++++++++++++++++++++++++--
 test/chart.test.ts  | 22 ++++++++++++++++++++++
 src/header.ts       |  8 ++++----
 README.md           |  2 +-
 5 files changed, 105 insertions(+), 14 deletions(-)`,
    ),
    command(
      "gh pr list -R example/shop",
      `214\tAdd a dark theme to the settings\tdark-theme\tOPEN\t2026-12-29T10:00:00Z
215\tKeep coupons when a guest signs in\tcoupons\tOPEN\t2026-12-28T10:00:00Z
216\tFind plurals\tplurals\tDRAFT\t2026-12-27T10:00:00Z
217\tLoad the receipts later\treceipts\tOPEN\t2026-12-26T10:00:00Z`,
    ),
    command(
      "gh run view 71 -R example/shop",
      `JOBS
✓ lint in 14s (ID 711)
✓ unit in 1m12s (ID 712)
X e2e in 4m3s (ID 713)
* preview (ID 714)`,
    ),
  ],
  "looks-read": () => [
    command(
      "sed -n 64,72p src/theme.ts",
      `export function themeOf(settings: Settings): Theme {
  // Someone's own choice comes before the system's.
  if (settings.theme !== "system") {
    return settings.theme;
  }
  return isDark() ? "dark" : "light";
}
`,
    ),
    tool(
      "read",
      { path: "/demo/skills/contrast/SKILL.md" },
      `---
name: contrast
description: Measure how well words can be read on their ground, and find a colour that's better.
---
`,
    ),
    tool(
      "mcp__bb__bb_mcp_call_tool",
      {
        name: "opspile__get_thread",
        arguments: { thread: "slack:demo:1" },
      },
      `{"thread":"slack:demo:1","title":"Can our shop follow the system's dark theme?","customer":"Example Shop","channel":"help-shop","platform":"slack","link":"https://example.com/help/1","resolution":"open","messages":[]}`,
    ),
    tool(
      "mcpecrets:get_secret",
      { repo: "example/vault", name: "STAGING_API_KEY" },
      "not-to-be-seen",
    ),
  ],
  "looks-answers": () => [
    command(
      "pnpm exec turbo run typecheck",
      `src/theme.ts(71,10): error TS2322: Type 'string' is not assignable to type 'Theme'.
src/chart.ts(41,3): error TS2304: Cannot find name 'palette'.`,
      { status: "error", exitCode: 2, completedAt: Date.now() + 134_000 },
    ),
    command("npx oxlint src", "Found 0 warnings and 0 errors."),
    command(
      "curl -s -w '%{http_code}' https://shop.example.com/api/health",
      `{"state":"ready","version":"4.12.0","parts":[]}200`,
    ),
    command(
      "curl -s -o /dev/null -w '%{http_code}' https://shop.example.com/night",
      "404",
    ),
    command("curl -fsSLO https://example.com/files/pictures-2.4.zip", "", {
      completedAt: Date.now() + 8000,
    }),
  ],
  "looks-several": () => [
    command(
      `bb thread show ${CHECKOUT} --json | head -5; python3 tidy.py; gh pr view 215 -R example/shop; gh pr checks 215 -R example/shop; git log --oneline -3`,
      `${check("lint", "pass")}
${check("unit", "pass")}
${check("e2e", "pending")}
1a2b3c4d Take the chart's colours from the theme
2b3c4d5e Add a switch for the dark theme
3c4d5e6f Keep coupons when a guest signs in`,
    ),
    card(
      {
        summary: "The page is ready.",
        questions: [
          {
            question: "Should the settings look like this?",
            options: ["Yes", "Larger switch", "Another place"],
            recommended: "Yes",
            contextImages: [
              "/demo/pictures/home-light.png",
              "/demo/pictures/home-dark.png",
            ],
          },
        ],
      },
      { startedAt: posted() - 80 * MINUTE },
    ),
    tool(
      "mcp__bb-bridge__snooze_this_thread",
      { pullRequestUrl: PULL.replace("211", "215").replace("demo", "shop") },
      `Snoozed until Sat 9:30 AM (${nextHour()}). It wakes early when it is told to.`,
      { startedAt: posted() },
    ),
  ],
  "looks-woken": () => [
    {
      ...said(
        `GitHub pull request #215 changed while this thread was snoozed.\nKeep coupons when a guest signs in\n${PULL.replace("211", "215").replace("demo", "shop")}\n\nWhat changed:\n- New review from Kim`,
      ),
      startedAt: posted() + 9 * MINUTE,
    },
  ],
  "looks-waiting": () => [
    command(
      `bb automation create --name "Look at the nightly run" --cron "30 8 * * 1-5" --timezone Europe/Berlin --json`,
      `{"id": "auto_nightly", "nextRunAt": ${Date.now() + 14 * 60 * MINUTE}}`,
    ),
    tool(
      "set_coordinator_status",
      {
        headline:
          "The dark theme waits for your answer about the icon’s colour",
      },
      "Status updated.",
    ),
    tool(
      "web_search_exa",
      { query: "contrast of chart labels" },
      `## 1. Contrast that works in the dark\n**URL:** https://example.com/guides/contrast\n\n## 2. A palette of twelve calm colours\n**URL:** https://example.org/palette\n\n## 3. How we measured our pages\n**URL:** https://www.example.net/measurements\n`,
    ),
    tool(
      "mcp__bb-bridge__snooze_this_thread",
      { pullRequestUrl: PULL },
      `Snoozed until Sat 9:30 AM (${nextHour()}). It wakes early when it is told to or when ${PULL} changes.`,
    ),
  ],
};
